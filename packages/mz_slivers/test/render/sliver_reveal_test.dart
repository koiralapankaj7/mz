import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

import '../support/test_host.dart';
import '../support/test_rows.dart';

void main() {
  group('reveal frame', _revealFrameTests);
  group('reveal index', _revealIndexTests);
  group('reveal outer pins', _revealOuterPinsTests);
  group('reveal edge coverage', _revealEdgeCoverageTests);
}

void _revealEdgeCoverageTests() {
  testWidgets(
    'revealIndex handles negative index, showOnScreen, and scroll deferral',
    (tester) async {
      final key = GlobalKey<MzSliverState>();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      var count = 50;
      Widget build() => MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 240,
            child: CustomScrollView(
              controller: controller,
              slivers: [
                MzSliver(
                  key: key,
                  delegate: testIndexed(
                    itemCount: count,
                    idAt: (i) => 'r$i',
                    extentAt: (_) => 40,
                    itemBuilder: (_, i) =>
                        SizedBox(height: 40, child: Text('r$i')),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpWidget(build());
      final render = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));

      // 1. Negative index completes immediately (lines 383-384).
      await render.revealItem(-1);

      // 2. showOnScreen with descendant: null falls through to super (246).
      render.showOnScreen();

      // 3. Reveal while scroll animation is active defers to scroll end (465),
      //    and shrinking count before scroll ends aborts cleanly (456).

      controller.animateTo(
        400,
        duration: const Duration(milliseconds: 200),
        curve: Curves.linear,
      );
      await tester.pump(const Duration(milliseconds: 50));
      final shrunkReveal = key.currentState!.revealIndex(45);
      count = 20;
      await tester.pumpWidget(build());
      await tester.pumpAndSettle();
      await shrunkReveal;

      // 4. Reveal already-in-view item while scrolling -> after scroll ends
      //    hits _revealStep already-in-view measured branch (488-490).

      controller.animateTo(
        80,
        duration: const Duration(milliseconds: 120),
        curve: Curves.linear,
      );
      await tester.pump(const Duration(milliseconds: 40));
      final inViewReveal = key.currentState!.revealIndex(3);
      await tester.pumpAndSettle();
      await inViewReveal;

      // 5. Reveal past count, then hold a drag gesture (isScrollingNotifier
      //    == true right now!) while growing count -> adoptRevealItem hits 108!
      final pastReveal = key.currentState!.revealIndex(35);
      final holdDrag = await tester.startGesture(const Offset(150, 120));
      await holdDrag.moveBy(const Offset(0, -40));
      await tester.pump();
      count = 50;
      await tester.pumpWidget(build());
      await holdDrag.up();
      await tester.pumpAndSettle();
      await pastReveal;

      // 6. _afterFrame cancels when a scroll starts before post-frame (151):
      //    schedule an animated reveal, then register a drag/scroll before
      //    post-frame executes.
      var bumped = false;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!bumped && controller.hasClients) {
          bumped = true;

          controller.animateTo(
            200,
            duration: const Duration(milliseconds: 150),
            curve: Curves.linear,
          );
        }
      });
      final animatedReveal = key.currentState!.revealIndex(
        48,
        duration: const Duration(milliseconds: 200),
      );
      await tester.pump();
      await tester.pumpAndSettle();
      await animatedReveal;

      // 7. _revealStep with _scrolledSinceLayout == false -> post-frame
      //    callback sees isScrollingNotifier == true (465) and stale geometry
      //    (478).
      final drag465 = await tester.startGesture(const Offset(150, 120));
      await drag465.moveBy(const Offset(0, -30));
      await tester.pump();
      final rev465 = key.currentState!.revealIndex(10);
      // Lift finger (isScrollingNotifier flips false with _scrolledSinceLayout
      // == false -> schedules _afterFrame(_revealStep)), then immediately
      // start another scroll before post-frame runs!
      await drag465.up();

      controller.animateTo(
        100,
        duration: const Duration(milliseconds: 120),
        curve: Curves.linear,
      );
      await tester.pumpAndSettle();
      await rev465;
    },
  );

  testWidgets(
    'revealStep waits on stale geometry (478) and unmeasured in-view (492-493)',
    (tester) async {
      final key = GlobalKey<MzSliverState>();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      var version = 0;
      Widget build() => MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 240,
            child: CustomScrollView(
              controller: controller,
              slivers: [
                MzSliver(
                  key: key,
                  pacing: const MzMountPacing(
                    chunkedMountBudget: 1,
                    progressiveMounting: true,
                    progressiveJumps: true,
                    firstLayoutFrames: 6,
                  ),
                  delegate: MzSliverChildBuilderDelegate(
                    childCount: 40,
                    dataVersion: version,
                    builder: (_, i) => SizedBox(
                      height: i == 3 ? 90 : 40,
                      child: Text('v$version-$i'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpWidget(build());
      // Start drag, queue reveal of unmeasured in-view item 3 (paced!), lift
      // finger so _revealStep runs on item 3 (in view & unmeasured -> 492-493).
      final drag1 = await tester.startGesture(const Offset(150, 120));
      await drag1.moveBy(const Offset(0, -10));
      await tester.pump();
      final revUnmeasured = key.currentState!.revealIndex(3);
      await drag1.up();
      await tester.pump();
      await tester.pumpAndSettle();
      await revUnmeasured;

      // Now trigger _revealStep while _geometryStale == true (478):
      // hold drag, queue reveal, lift finger (schedules _afterFrame), bump
      // dataVersion before post-frame runs!
      final drag2 = await tester.startGesture(const Offset(150, 120));
      await drag2.moveBy(const Offset(0, -10));
      await tester.pump();
      final revStale = key.currentState!.revealIndex(5);
      await drag2.up();
      version++;
      await tester.pumpWidget(build());
      await tester.pumpAndSettle();
      await revStale;
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'SliverConstrainedCrossAxis reveal defers correction after frame',
    (tester) async {
      final key = GlobalKey<MzSliverState>();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 400,
            height: 240,
            child: CustomScrollView(
              controller: controller,
              slivers: [
                SliverConstrainedCrossAxis(
                  maxExtent: 300,
                  sliver: MzSliver(
                    key: key,
                    delegate: MzSliverChildBuilderDelegate(
                      childCount: 60,
                      // Variable unmeasured heights so measuring at target
                      // shifts position and triggers revealCorrection move != 0
                      // while acceptsScrollOffsetCorrection == false!
                      builder: (_, i) => SizedBox(
                        height: i < 30 ? 30 : 95,
                        child: Text('cc$i'),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      final ccDone = key.currentState!.revealIndex(45);
      await tester.pumpAndSettle();
      await ccDone;
      expect(find.text('cc45'), findsOneWidget);
    },
  );

  testWidgets(
    'reveal after closed nested header (1013) & reverse frame-1 reveal (1046)',
    (tester) async {
      // 1. Header 0 (depth 0), header 1 (depth 1), footer 4 (level 0 closes
      //    section 0 so item 10 has pinParentAt == -1 while headers[k-1] == 1
      //    has pinParentAt(1) == 0 >= 0 -> hits line 1013!).
      final keyNested = GlobalKey<MzSliverState>();
      final ctrlNested = ScrollController();
      addTearDown(ctrlNested.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 240,
              child: CustomScrollView(
                controller: ctrlNested,
                slivers: [
                  MzSliver(
                    key: keyNested,
                    delegate: MzSliverChildBuilderDelegate(
                      childCount: 30,
                      itemKindBuilder: (i) => switch (i) {
                        0 => const MzSliverItemKind.header(level: 0),
                        1 => const MzSliverItemKind.header(level: 1),
                        4 => const MzSliverItemKind.footer(level: 0),
                        _ => MzSliverItemKind.item,
                      },
                      itemExtentBuilder: (_) => 40,
                      builder: (_, i) =>
                          SizedBox(height: 40, child: Text('n$i')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final nestedDone = keyNested.currentState!.revealIndex(10);
      await tester.pumpAndSettle();
      await nestedDone;
      expect(find.text('n10'), findsOneWidget);

      // 2. GrowthDirection.reverse + reveal scheduled in sibling initState
      //    before first layout (!offset.hasContentDimensions -> line 1046!).
      final centerKey = UniqueKey();
      final keyRev = GlobalKey<MzSliverState>();
      final ctrlRev = ScrollController();
      addTearDown(ctrlRev.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 240,
              child: CustomScrollView(
                controller: ctrlRev,
                center: centerKey,
                slivers: [
                  MzSliver(
                    key: keyRev,
                    delegate: testIndexed(
                      itemCount: 40,
                      idAt: (i) => 'rev$i',
                      extentAt: (_) => 40,
                      itemBuilder: (_, i) =>
                          SizedBox(height: 40, child: Text('rev$i')),
                    ),
                  ),
                  SliverToBoxAdapter(
                    key: centerKey,
                    child: _RevealInInitState(
                      onInit: () {
                        final s = keyRev.currentState;
                        if (s != null) unawaited(s.revealIndex(30));
                      },
                      child: const SizedBox(height: 40, child: Text('center')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('rev30'), findsOneWidget);
    },
  );
}

class _RevealInInitState extends StatefulWidget {
  const _RevealInInitState({required this.onInit, required this.child});
  final VoidCallback onInit;
  final Widget child;

  @override
  State<_RevealInInitState> createState() => _RevealInInitStateState();
}

class _RevealInInitStateState extends State<_RevealInInitState> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

// ---- reveal frame ----

// When a reveal moves (MzSliverReveal): it is recorded where it is asked,
// and this list's next layout makes its first move, as a scroll offset
// correction or by starting an animation with that frame as its start, so
// the item lands in the frame it would land in had the reveal scrolled at
// once; a row already in place lays nothing out.

Widget _frameHost(
  GlobalKey<MzSliverState> list,
  ScrollController controller, {
  bool tickers = true,
  void Function(SchedulerPhase phase)? heard,
}) => MaterialApp(
  home: TickerMode(
    enabled: tickers,
    child: NotificationListener<ScrollNotification>(
      onNotification: (_) {
        heard?.call(SchedulerBinding.instance.schedulerPhase);
        return false;
      },
      child: CustomScrollView(
        controller: controller,
        slivers: [
          MzSliver(
            key: list,
            delegate: testIndexed(
              itemCount: 1000,
              idAt: (i) => 's$i',
              extentAt: (_) => 40,
              itemBuilder: (_, i) => SizedBox(height: 40, child: Text('s$i')),
            ),
          ),
        ],
      ),
    ),
  ),
);

void _revealFrameTests() {
  tearDown(() => debugMzSliverCounters = null);

  testWidgets('a reveal asked between frames lands in the next frame, as '
      "that frame's layout corrects its scroll offset", (tester) async {
    final list = GlobalKey<MzSliverState>();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final phases = <SchedulerPhase>[];
    await tester.pumpWidget(_frameHost(list, controller, heard: phases.add));
    unawaited(list.currentState!.revealIndex(700, alignment: 0));
    // Recorded, not run: the position has not moved and nobody heard it.
    expect(controller.offset, 0);
    expect(phases, isEmpty);
    await tester.pump();
    expect(controller.offset, 700 * 40);
    expect(tester.getTopLeft(find.text('s700')).dy, 0);
    // A scroll offset correction, as RenderSliverList corrects an
    // estimate: the position moves without a scroll notification.
    expect(phases, isEmpty);
  });

  testWidgets('an animated reveal asked between frames starts with the next '
      'frame', (tester) async {
    final list = GlobalKey<MzSliverState>();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_frameHost(list, controller));
    var done = false;
    unawaited(
      list.currentState!
          .revealIndex(
            500,
            alignment: 0,
            duration: const Duration(milliseconds: 100),
            curve: Curves.linear,
          )
          .then((_) => done = true),
    );
    await tester.pump();
    expect(controller.offset, 0);
    // Animation starts in the post-frame callback so ScrollStartNotification
    // never fires during performLayout; the next frame is its t=0 tick.
    await tester.pump();
    expect(controller.offset, 0);
    await tester.pump(const Duration(milliseconds: 50));
    expect(controller.offset, closeTo(500 * 40 / 2, 0.01));
    await tester.pump(const Duration(milliseconds: 50));
    expect(controller.offset, 500 * 40);
    await tester.pumpAndSettle();
    expect(done, isTrue);
  });

  testWidgets('a reveal of a row in place lays nothing out', (tester) async {
    final list = GlobalKey<MzSliverState>();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_frameHost(list, controller));
    final counters = debugMzSliverCounters = MzSliverCounters();
    var done = false;
    unawaited(list.currentState!.revealIndex(3).then((_) => done = true));
    await tester.pump();
    expect(done, isTrue);
    expect(controller.offset, 0);
    expect(counters.layouts, 0);
    debugMzSliverCounters = null;
  });

  testWidgets('a newer reveal completes the one it replaces', (tester) async {
    final list = GlobalKey<MzSliverState>();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_frameHost(list, controller));
    final ended = <int>[];
    unawaited(
      list.currentState!
          .revealIndex(300, duration: const Duration(milliseconds: 200))
          .then((_) => ended.add(300)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    unawaited(list.currentState!.revealIndex(600).then((_) => ended.add(600)));
    await tester.pump();
    expect(ended, [300]);
    await tester.pumpAndSettle();
    expect(ended, [300, 600]);
    expect(find.text('s600'), findsOneWidget);
  });

  testWidgets('a reveal waits for the list to be shown (its TickerMode), as '
      'its scroll animation does', (tester) async {
    final list = GlobalKey<MzSliverState>();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_frameHost(list, controller, tickers: false));
    var done = false;
    unawaited(
      list.currentState!
          .revealIndex(700, alignment: 0)
          .then((_) => done = true),
    );
    await tester.pump();
    // The list's layout this frame placed it: it was not in place.
    expect(controller.offset, 700 * 40);
    await tester.pumpAndSettle();
    expect(done, isTrue);
  });

  testWidgets('a reveal of a row in place in a hidden list ends after the '
      'frame', (tester) async {
    final list = GlobalKey<MzSliverState>();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_frameHost(list, controller, tickers: false));
    var done = false;
    unawaited(list.currentState!.revealIndex(3).then((_) => done = true));
    await tester.pump();
    // No ticker waits for the list to be shown: the enclosing scroll views
    // (none here) are told after the frame, and the reveal ends there.
    expect(done, isTrue);
    expect(controller.offset, 0);
  });

  testWidgets('a reveal past the items asked between frames leaves the reveal '
      'in flight alone', (tester) async {
    final list = GlobalKey<MzSliverState>();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_frameHost(list, controller));
    var landed = false;
    unawaited(
      list.currentState!
          .revealIndex(
            500,
            alignment: 0,
            duration: const Duration(milliseconds: 100),
          )
          .then((_) => landed = true),
    );
    await tester.pump();
    var done = false;
    unawaited(list.currentState!.revealIndex(5000).then((_) => done = true));
    await Future<void>.value();
    expect(done, isTrue);
    await tester.pumpAndSettle();
    expect(landed, isTrue);
    expect(controller.offset, 500 * 40);
  });

  // Rows of 15 px with a 2000 px row every 97: the estimate swings as the
  // tall rows measure. Without measuring the rows the corrected pass shows,
  // the reveal of item 1500 needed more than ten corrections, and a cap of
  // four left it 14642 px above the view.
  for (final target in [600, 1500, 1990]) {
    testWidgets('a reveal whose estimates are far off lands exactly '
        '(item $target)', (tester) async {
      double height(int i) => i % 97 == 0 ? 2000 : 15;
      final list = GlobalKey<MzSliverState>();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: CustomScrollView(
            controller: controller,
            slivers: [
              MzSliver(
                key: list,
                delegate: testIndexed(
                  itemCount: 2000,
                  idAt: (i) => 'r$i',
                  itemBuilder: (_, i) =>
                      SizedBox(height: height(i), child: Text('r$i')),
                ),
              ),
            ],
          ),
        ),
      );
      var done = false;
      unawaited(
        list.currentState!
            .revealIndex(target, alignment: 0)
            .then((_) => done = true),
      );
      await tester.pump();
      // At the top, or as far up as the end allows (the ten 15 px rows
      // after item 1990).
      final top = target == 1990 ? 600.0 - 10 * 15 : 0.0;
      expect(tester.getTopLeft(find.text('r$target')).dy, top);
      await tester.pumpAndSettle();
      expect(done, isTrue);
      expect(tester.getTopLeft(find.text('r$target')).dy, top);
    });
  }

  testWidgets('a list in a page that waited for its scroll animation scrolls '
      'the page in the frame it lands', (tester) async {
    final list = GlobalKey<MzSliverState>();
    final inner = ScrollController();
    addTearDown(inner.dispose);
    final page = ScrollController();
    addTearDown(page.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: CustomScrollView(
          controller: page,
          slivers: [
            const SliverToBoxAdapter(child: SizedBox(height: 500)),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 300,
                child: CustomScrollView(
                  controller: inner,
                  slivers: [
                    MzSliver(
                      key: list,
                      delegate: testIndexed(
                        itemCount: 100,
                        idAt: (i) => 's$i',
                        extentAt: (_) => 40,
                        itemBuilder: (_, i) =>
                            SizedBox(height: 40, child: Text('s$i')),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 800)),
          ],
        ),
      ),
    );

    inner.animateTo(
      400,
      duration: const Duration(milliseconds: 100),
      curve: Curves.linear,
    );
    await tester.pump();
    unawaited(list.currentState!.revealIndex(50, alignment: 1));
    await tester.pump(const Duration(milliseconds: 50));
    expect(page.offset, 0);
    // The frame whose tick ends the animation: the list lands s50 at its
    // bottom, and the page scrolls it up to the fold in the same frame.
    await tester.pump(const Duration(milliseconds: 60));
    expect(inner.offset, 51 * 40 - 300);
    expect(page.offset, 200);
    expect(tester.getRect(find.text('s50')).bottom, 600);
  });
}

// ---- reveal index ----

Future<GlobalKey<MzSliverState>> _pumpList(WidgetTester tester) async {
  final key = GlobalKey<MzSliverState>();
  await tester.pumpWidget(
    MaterialApp(
      home: CustomScrollView(
        slivers: [
          MzSliver(
            key: key,
            delegate: testIndexed(
              itemCount: 1001,
              idAt: (i) => 's$i',
              kindAt: (i) => i == 0 ? TestRowKind.header : TestRowKind.item,
              sectionIdAt: (i) => i == 0 ? null : 's0',
              extentAt: (_) => 40,
              itemBuilder: (_, i) => SizedBox(height: 40, child: Text('s$i')),
            ),
          ),
        ],
      ),
    ),
  );
  return key;
}

void _revealIndexTests() {
  testWidgets('revealIndex scrolls an unmounted item below the pinned header', (
    tester,
  ) async {
    final key = GlobalKey<MzSliverState>();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: CustomScrollView(
          controller: controller,
          slivers: [
            MzSliver(
              key: key,
              delegate: testIndexed(
                itemCount: 1001,
                idAt: (i) => 's$i',
                kindAt: (i) => i == 0 ? TestRowKind.header : TestRowKind.item,
                sectionIdAt: (i) => i == 0 ? null : 's0',
                extentAt: (_) => 40,
                itemBuilder: (_, i) => SizedBox(height: 40, child: Text('s$i')),
              ),
            ),
          ],
        ),
      ),
    );
    expect(find.text('s700'), findsNothing);
    unawaited(key.currentState!.revealIndex(700));
    await tester.pump();
    final top = tester.getTopLeft(find.text('s700')).dy;
    expect(top, greaterThanOrEqualTo(40));
    expect(top + 40, lessThanOrEqualTo(600));
    // An index past the items completes at once and scrolls nothing.
    var done = false;
    unawaited(key.currentState!.revealIndex(5000).then((_) => done = true));
    await Future<void>.value();
    expect(done, isTrue);
  });

  // A parent that builds the list with new items reveals one of them as
  // it builds: the list's layout in that frame has the item. One the
  // build does not bring is dropped there.
  testWidgets('revealIndex asked as the tree builds reaches a new item', (
    tester,
  ) async {
    final key = GlobalKey<MzSliverState>();
    Widget list(int count, {int? reveal}) => MaterialApp(
      home: CustomScrollView(
        slivers: [
          Builder(
            builder: (context) {
              if (reveal != null) {
                unawaited(key.currentState!.revealIndex(reveal));
              }
              return MzSliver(
                key: key,
                delegate: testIndexed(
                  itemCount: count,
                  idAt: (i) => 'n$i',
                  kindAt: (_) => TestRowKind.item,
                  extentAt: (_) => 40,
                  itemBuilder: (_, i) =>
                      SizedBox(height: 40, child: Text('n$i')),
                ),
              );
            },
          ),
        ],
      ),
    );
    await tester.pumpWidget(list(10));
    await tester.pumpWidget(list(100, reveal: 90));
    expect(find.text('n90'), findsOneWidget);
    await tester.pumpWidget(list(100, reveal: 500));
    expect(tester.takeException(), isNull);
    expect(find.text('n90'), findsOneWidget);
  });

  testWidgets('alignment 0 places the item just below the pinned header', (
    tester,
  ) async {
    final key = await _pumpList(tester);
    unawaited(key.currentState!.revealIndex(300, alignment: 0));
    await tester.pump();
    expect(tester.getTopLeft(find.text('s300')).dy, 40);
  });

  testWidgets('items in no section stay clear of the header before them', (
    tester,
  ) async {
    // A table header: a top-level header with rows outside any section.
    final key = GlobalKey<MzSliverState>();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: CustomScrollView(
          controller: controller,
          slivers: [
            MzSliver(
              key: key,
              delegate: testIndexed(
                itemCount: 1001,
                idAt: (i) => 's$i',
                kindAt: (i) => i == 0 ? TestRowKind.header : TestRowKind.item,
                extentAt: (_) => 40,
                itemBuilder: (_, i) => SizedBox(height: 40, child: Text('s$i')),
              ),
            ),
          ],
        ),
      ),
    );
    unawaited(key.currentState!.revealIndex(300, alignment: 0));
    await tester.pump();
    expect(tester.getTopLeft(find.text('s300')).dy, 40);
    // Scrolling back up the least distance stops under the header too.
    controller.jumpTo(20000);
    await tester.pump();
    unawaited(key.currentState!.revealIndex(300));
    await tester.pump();
    expect(tester.getTopLeft(find.text('s300')).dy, 40);
  });

  testWidgets('alignment 0.5 centres the item in the unobstructed band', (
    tester,
  ) async {
    final key = await _pumpList(tester);
    unawaited(key.currentState!.revealIndex(300, alignment: 0.5));
    await tester.pump();
    // Band 40..600 is 560 tall; a 40 tall item centred starts at 300.
    expect(tester.getTopLeft(find.text('s300')).dy, 300);
  });

  for (final alignment in [0.0, 0.5, 1.0]) {
    testWidgets('a row taller than the view stands at alignment $alignment '
        'where Scrollable.ensureVisible puts it', (tester) async {
      Widget row(int i) => SizedBox(
        key: ValueKey(i),
        height: i == 20 ? 900 : 60,
        child: Text('$i'),
      );
      Future<double> topOf(Widget list, Future<void> Function() show) async {
        await tester.pumpWidget(
          Directionality(textDirection: TextDirection.ltr, child: list),
        );
        await show();
        await tester.pumpAndSettle();
        return tester.getTopLeft(find.text('20')).dy;
      }

      final flutter = await topOf(
        SingleChildScrollView(
          child: Column(children: [for (var i = 0; i < 40; i++) row(i)]),
        ),
        () => Scrollable.ensureVisible(
          tester.element(find.text('20')),
          alignment: alignment,
        ),
      );
      final key = GlobalKey<MzSliverState>();
      final ours = await topOf(
        CustomScrollView(
          slivers: [
            MzSliver(
              key: key,
              delegate: MzSliverChildBuilderDelegate(
                builder: (_, i) => row(i),
                childCount: 40,
              ),
            ),
          ],
        ),
        () async => unawaited(
          key.currentState!.revealIndex(20, alignment: alignment),
        ),
      );
      expect(ours, moreOrLessEquals(flutter));
      expect(ours + 900, moreOrLessEquals(900 - 300 * alignment));
    });
  }

  testWidgets('alignment clamps to the scroll range', (tester) async {
    final key = await _pumpList(tester);
    unawaited(key.currentState!.revealIndex(1000, alignment: 0));
    await tester.pump();
    expect(tester.getBottomLeft(find.text('s1000')).dy, 600);
  });

  for (final alignment in [double.nan, double.infinity, -double.infinity]) {
    testWidgets('a non-finite alignment ($alignment) asserts', (tester) async {
      final key = await _pumpList(tester);
      expect(
        () => key.currentState!.revealIndex(300, alignment: alignment),
        throwsAssertionError,
      );
    });
  }

  testWidgets('alignment outside 0..1 extrapolates past the band edges', (
    tester,
  ) async {
    final key = await _pumpList(tester);
    // The band 40..600 leaves 520 px around a 40 px item.
    unawaited(key.currentState!.revealIndex(300, alignment: -0.05));
    await tester.pump();
    expect(tester.getTopLeft(find.text('s300')).dy, 40 - 26);
    unawaited(key.currentState!.revealIndex(300, alignment: 1.05));
    await tester.pump();
    expect(tester.getTopLeft(find.text('s300')).dy, 40 + 520 + 26);
  });

  _measuredRevealTests();
  _footerRevealTests();
  _inFrameRevealTests();
}

double _cycledExtent(int i) => const [40.0, 70.0, 100.0][i % 3];

MzSliverChildDelegate _measuredRows(int count) => testIndexed(
  itemCount: count,
  idAt: (i) => 's$i',
  itemBuilder: (_, i) => SizedBox(height: _cycledExtent(i), child: Text('s$i')),
);

/// Sections of a 50 tall header (`h<s>`), ten rows (`r<s>-<r>`) and, with
/// [footers], a 24 tall footer (`f<s>`). [nested] wraps every three
/// sections in an outer group with a 60 tall header (`g<k>`) and, with
/// [footers], a 30 tall footer (`gf<k>`). Rows are 40 tall when
/// [declared], else measured with extents cycling 40 / 70 / 100.
class _Plan {
  _Plan({
    required int sections,
    required this.declared,
    this.footers = false,
    this.nested = false,
  }) {
    void add(String id, TestRowKind kind, String? parent, double h) {
      _ids.add(id);
      _kinds.add(kind);
      _parents.add(parent);
      _extents.add(h);
    }

    String? outer;
    for (var s = 0; s < sections; s++) {
      if (nested && s % 3 == 0) {
        outer = 'g${s ~/ 3}';
        add(outer, TestRowKind.header, null, 60);
      }
      add('h$s', TestRowKind.header, outer, 50);
      for (var r = 0; r < 10; r++) {
        final extent = declared ? 40.0 : _cycledExtent(_ids.length);
        add('r$s-$r', TestRowKind.item, 'h$s', extent);
      }
      if (footers) add('f$s', TestRowKind.footer, 'h$s', 24);
      if (nested && footers && (s % 3 == 2 || s == sections - 1)) {
        add('gf${s ~/ 3}', TestRowKind.footer, outer, 30);
      }
    }
  }

  final bool declared;
  final bool footers;
  final bool nested;
  final _ids = <String>[];
  final _kinds = <TestRowKind>[];
  final _parents = <String?>[];
  final _extents = <double>[];

  int indexOf(String id) => _ids.indexOf(id);

  MzSliverChildDelegate get data => testIndexed(
    itemCount: _ids.length,
    idAt: (i) => _ids[i],
    kindAt: (i) => _kinds[i],
    sectionIdAt: (i) => _parents[i],
    extentAt: declared
        ? (i) => _kinds[i] == TestRowKind.item ? _extents[i] : null
        : null,
    dataVersion: (_ids.length, declared, footers, nested),
    itemBuilder: (_, i) => SizedBox(height: _extents[i], child: Text(_ids[i])),
  );
}

Widget _host(
  GlobalKey<MzSliverState> key,
  MzSliverChildDelegate data,
  ScrollController controller,
) => testHost([MzSliver(key: key, delegate: data)], controller: controller);

/// Rows without declared extents: the first move targets estimates.
void _measuredRevealTests() {
  group('measured rows', () {
    late ScrollController controller;
    setUp(() => controller = ScrollController());
    tearDown(() => controller.dispose());

    for (final alignment in <double?>[null, 1]) {
      testWidgets('reveal shows the last item (alignment $alignment)', (
        tester,
      ) async {
        final key = GlobalKey<MzSliverState>();
        await tester.pumpWidget(_host(key, _measuredRows(300), controller));
        unawaited(key.currentState!.revealIndex(299, alignment: alignment));
        await tester.pumpAndSettle();
        expect(controller.position.pixels, controller.position.maxScrollExtent);
        expect(tester.getBottomLeft(find.text('s299')).dy, 600);
      });
    }

    // The layout at the new position corrects from the measured rows in
    // the same frame: no frame shows the item where the estimates put it.
    for (final (index, alignment) in [(150, 0.5), (299, null)]) {
      testWidgets('a reveal of item $index (alignment $alignment) lands on '
          'its first frame', (tester) async {
        final key = GlobalKey<MzSliverState>();
        await tester.pumpWidget(_host(key, _measuredRows(300), controller));
        unawaited(key.currentState!.revealIndex(index, alignment: alignment));
        await tester.pump();
        final rect = tester.getRect(find.text('s$index'));
        if (alignment == null) {
          expect(rect.bottom, 600);
          expect(
            controller.position.pixels,
            controller.position.maxScrollExtent,
          );
        } else {
          expect(rect.center.dy, 300);
        }
        final pixels = controller.position.pixels;
        await tester.pumpAndSettle();
        expect(controller.position.pixels, pixels);
      });
    }

    testWidgets('an animated reveal lands on the last item', (tester) async {
      final key = GlobalKey<MzSliverState>();
      await tester.pumpWidget(_host(key, _measuredRows(300), controller));
      unawaited(
        key.currentState!.revealIndex(
          299,
          duration: const Duration(milliseconds: 300),
        ),
      );
      await tester.pumpAndSettle();
      expect(controller.position.pixels, controller.position.maxScrollExtent);
      expect(tester.getBottomLeft(find.text('s299')).dy, 600);
    });

    for (final duration in [Duration.zero, const Duration(milliseconds: 300)]) {
      testWidgets(
        'alignment 0 lands below the pinned header mid-list ($duration)',
        (tester) async {
          final key = GlobalKey<MzSliverState>();
          final plan = _Plan(sections: 40, declared: false);
          await tester.pumpWidget(_host(key, plan.data, controller));
          unawaited(
            key.currentState!.revealIndex(
              plan.indexOf('r20-5'),
              alignment: 0,
              duration: duration,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.getTopLeft(find.text('h20')).dy, 0);
          expect(tester.getTopLeft(find.text('r20-5')).dy, 50);
        },
      );
    }

    testWidgets('least distance shows a far row fully below the header', (
      tester,
    ) async {
      final key = GlobalKey<MzSliverState>();
      final plan = _Plan(sections: 40, declared: false);
      await tester.pumpWidget(_host(key, plan.data, controller));
      unawaited(key.currentState!.revealIndex(plan.indexOf('r30-5')));
      await tester.pumpAndSettle();
      final row = tester.getRect(find.text('r30-5'));
      expect(row.bottom, 600);
      expect(row.top, greaterThanOrEqualTo(50));
    });
  });
}

/// Headers and footers cannot declare an extent, so they are estimated
/// until measured.
void _footerRevealTests() {
  group('pinned footers', () {
    late ScrollController controller;
    setUp(() => controller = ScrollController());
    tearDown(() => controller.dispose());

    for (final nested in [false, true]) {
      // Headers pinned above a row of the third section of a group.
      final pinned = nested ? 60 + 50 : 50;
      testWidgets('alignment 0 lands below the headers with declared rows '
          '(nested: $nested)', (tester) async {
        final key = GlobalKey<MzSliverState>();
        final plan = _Plan(
          sections: 40,
          declared: true,
          footers: true,
          nested: nested,
        );
        await tester.pumpWidget(_host(key, plan.data, controller));
        // Measure a few headers and footers first.
        unawaited(
          key.currentState!.revealIndex(plan.indexOf('r4-3'), alignment: 0),
        );
        await tester.pumpAndSettle();
        unawaited(
          key.currentState!.revealIndex(plan.indexOf('r26-3'), alignment: 0),
        );
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(find.text('r26-3')).dy, pinned);
      });

      testWidgets('alignment 0 lands below the headers after removing footers '
          '(nested: $nested)', (tester) async {
        final key = GlobalKey<MzSliverState>();
        final withFooters = _Plan(
          sections: 40,
          declared: true,
          footers: true,
          nested: nested,
        );
        await tester.pumpWidget(_host(key, withFooters.data, controller));
        // Measure a few footers before they go away.
        unawaited(
          key.currentState!.revealIndex(
            withFooters.indexOf('r4-3'),
            alignment: 0,
          ),
        );
        await tester.pumpAndSettle();
        final plan = _Plan(sections: 40, declared: true, nested: nested);
        await tester.pumpWidget(_host(key, plan.data, controller));
        unawaited(
          key.currentState!.revealIndex(plan.indexOf('r26-3'), alignment: 0),
        );
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(find.text('r26-3')).dy, pinned);
      });
    }

    testWidgets('unmeasured headers are estimated from headers only', (
      tester,
    ) async {
      final key = GlobalKey<MzSliverState>();
      final withFooters = _Plan(sections: 40, declared: true, footers: true);
      await tester.pumpWidget(_host(key, withFooters.data, controller));
      expect(find.text('f0'), findsOneWidget);
      // The 24 tall footers measured above must not shrink the estimate of
      // the 50 tall headers once the footers are gone.
      final plan = _Plan(sections: 40, declared: true);
      await tester.pumpWidget(_host(key, plan.data, controller));
      expect(controller.position.maxScrollExtent, 40 * (50 + 10 * 40) - 600);
    });

    testWidgets('alignment 0 lands below the header with measured rows', (
      tester,
    ) async {
      final key = GlobalKey<MzSliverState>();
      final plan = _Plan(sections: 40, declared: false, footers: true);
      await tester.pumpWidget(_host(key, plan.data, controller));
      unawaited(
        key.currentState!.revealIndex(plan.indexOf('r25-3'), alignment: 0),
      );
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('r25-3')).dy, 50);
    });

    testWidgets('alignment 1 lands just above the pinned footer', (
      tester,
    ) async {
      final key = GlobalKey<MzSliverState>();
      final plan = _Plan(sections: 40, declared: false, footers: true);
      await tester.pumpWidget(_host(key, plan.data, controller));
      unawaited(
        key.currentState!.revealIndex(plan.indexOf('r25-3'), alignment: 1),
      );
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(find.text('r25-3')).dy, 600 - 24);
    });

    testWidgets('a second reveal of a landed item does not move', (
      tester,
    ) async {
      final key = GlobalKey<MzSliverState>();
      final plan = _Plan(sections: 40, declared: false, footers: true);
      await tester.pumpWidget(_host(key, plan.data, controller));
      final index = plan.indexOf('r25-3');
      unawaited(key.currentState!.revealIndex(index, alignment: 0.5));
      await tester.pumpAndSettle();
      final landed = controller.position.pixels;
      unawaited(key.currentState!.revealIndex(index, alignment: 0.5));
      await tester.pumpAndSettle();
      expect(controller.position.pixels, landed);
    });
  });

  group('the viewport around the list', () {
    // Reveal measures the item where the viewport lays it out: before the
    // center the list grows against the axis, and a RenderViewport puts
    // scroll offset zero `anchor` of the way down.
    final controller = ScrollController();
    tearDownAll(controller.dispose);

    /// 100 rows of 40 px, [header] pinned first, in a 600 px viewport;
    /// [beforeCenter] puts a 2000 px center sliver after the list.
    Future<GlobalKey<MzSliverState>> pump(
      WidgetTester tester, {
      bool beforeCenter = false,
      double anchor = 0,
      bool reverse = false,
      bool header = false,
    }) async {
      final key = GlobalKey<MzSliverState>();
      const center = Key('center');
      await tester.pumpWidget(
        MaterialApp(
          home: CustomScrollView(
            controller: controller,
            center: beforeCenter ? center : null,
            anchor: anchor,
            reverse: reverse,
            slivers: [
              MzSliver(
                key: key,
                delegate: testIndexed(
                  itemCount: 100,
                  idAt: (i) => 's$i',
                  kindAt: (i) =>
                      header && i == 0 ? TestRowKind.header : TestRowKind.item,
                  sectionIdAt: (i) => header && i > 0 ? 's0' : null,
                  extentAt: (_) => 40,
                  itemBuilder: (_, i) =>
                      SizedBox(height: 40, child: Text('s$i')),
                ),
              ),
              if (beforeCenter)
                const SliverToBoxAdapter(
                  key: center,
                  child: SizedBox(height: 2000),
                ),
            ],
          ),
        ),
      );
      controller.jumpTo(0);
      await tester.pump();
      return key;
    }

    Rect rectOf(WidgetTester tester, String text) =>
        tester.getRect(find.text(text));

    for (final anchor in [0.0, 0.5]) {
      group('before the center (anchor $anchor)', () {
        testWidgets('the least distance shows the item', (tester) async {
          final key = await pump(tester, beforeCenter: true, anchor: anchor);
          unawaited(key.currentState!.revealIndex(40));
          await tester.pumpAndSettle();
          // Rows before the center lie at negative scroll offsets.
          expect(controller.offset, lessThan(0));
          // Row 40 is 41 rows above the center; scrolled up the least
          // distance, it lands at the viewport's top.
          expect(rectOf(tester, 's40').top, 0);
        });

        for (final (alignment, top) in [
          (0.0, 0.0),
          (0.5, 280.0),
          (1.0, 560.0),
        ]) {
          testWidgets('alignment $alignment', (tester) async {
            final key = await pump(tester, beforeCenter: true, anchor: anchor);
            unawaited(key.currentState!.revealIndex(40, alignment: alignment));
            await tester.pumpAndSettle();
            expect(rectOf(tester, 's40').top, top);
          });
        }
      });
    }

    testWidgets('before the center of a reversed scroll view', (tester) async {
      final key = await pump(tester, beforeCenter: true, reverse: true);
      unawaited(key.currentState!.revealIndex(40, alignment: 0));
      await tester.pumpAndSettle();
      // Alignment 0 is the leading edge: the bottom of a reversed view.
      expect(rectOf(tester, 's40').bottom, 600);
    });

    for (final anchor in [0.5, 0.9]) {
      group('after the center (anchor $anchor)', () {
        testWidgets('the least distance shows the item', (tester) async {
          final key = await pump(tester, anchor: anchor);
          unawaited(key.currentState!.revealIndex(40));
          await tester.pumpAndSettle();
          expect(rectOf(tester, 's40').bottom, 600);
        });

        testWidgets('alignment 0 puts the item at the top', (tester) async {
          final key = await pump(tester, anchor: anchor);
          unawaited(key.currentState!.revealIndex(40, alignment: 0));
          await tester.pumpAndSettle();
          expect(rectOf(tester, 's40').top, 0);
        });

        testWidgets('an item in view does not move', (tester) async {
          final key = await pump(tester, anchor: anchor);
          // Row 0 lies at anchor * 600, inside the viewport.
          unawaited(key.currentState!.revealIndex(0));
          await tester.pumpAndSettle();
          expect(controller.offset, 0);
        });
      });
    }

    testWidgets('after the center, below a pinned header (anchor 0.5)', (
      tester,
    ) async {
      final key = await pump(tester, anchor: 0.5, header: true);
      unawaited(key.currentState!.revealIndex(40, alignment: 0));
      await tester.pumpAndSettle();
      expect(rectOf(tester, 's40').top, 40);
    });
  });

  group('the scroll views and slivers around the list', () {
    MzSliver list(GlobalKey<MzSliverState> key, {bool header = false}) =>
        MzSliver(
          key: key,
          delegate: testIndexed(
            itemCount: 100,
            idAt: (i) => 's$i',
            kindAt: (i) =>
                header && i == 0 ? TestRowKind.header : TestRowKind.item,
            sectionIdAt: (i) => header && i > 0 ? 's0' : null,
            extentAt: (_) => 40,
            itemBuilder: (_, i) => SizedBox(height: 40, child: Text('s$i')),
          ),
        );

    Rect rectOf(WidgetTester tester, String text) =>
        tester.getRect(find.text(text));

    testWidgets('a shrink-wrapped list scrolls the page around it', (
      tester,
    ) async {
      // Its own viewport cannot scroll; the page then shows the item the
      // least distance, as RenderObject.showOnScreen does.
      final key = GlobalKey<MzSliverState>();
      final page = ScrollController();
      addTearDown(page.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: SingleChildScrollView(
            controller: page,
            child: Column(
              children: [
                const SizedBox(height: 300),
                CustomScrollView(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  slivers: [list(key)],
                ),
              ],
            ),
          ),
        ),
      );
      unawaited(key.currentState!.revealIndex(20));
      await tester.pumpAndSettle();
      // s20 lies at 1100..1140: the page scrolls it to the bottom.
      expect(page.offset, 540);
      expect(rectOf(tester, 's20').bottom, 600);

      unawaited(key.currentState!.revealIndex(2));
      await tester.pumpAndSettle();
      expect(page.offset, 380);
      expect(rectOf(tester, 's2').top, 0);
    });

    // Asked from a layout callback above the list (as a table reveals a
    // row it was asked for before it built the row): no scroll starts in
    // that layout. The list's layout places the item and the page scrolls
    // after the frame; nobody hears a scroll during the layout.
    for (final own in [false, true]) {
      testWidgets('a reveal asked in a layout callback scrolls nothing in '
          'that layout${own ? ' (the list scrolls too)' : ''}', (tester) async {
        final key = GlobalKey<MzSliverState>();
        final page = ScrollController();
        addTearDown(page.dispose);
        final phases = <SchedulerPhase>[];
        var ask = false;
        late StateSetter setAsk;
        await tester.pumpWidget(
          MaterialApp(
            home: NotificationListener<ScrollNotification>(
              onNotification: (_) {
                phases.add(SchedulerBinding.instance.schedulerPhase);
                return false;
              },
              child: SingleChildScrollView(
                controller: page,
                child: Column(
                  children: [
                    SizedBox(height: own ? 500 : 300),
                    StatefulBuilder(
                      builder: (context, setState) {
                        setAsk = setState;
                        return LayoutBuilder(
                          builder: (context, constraints) {
                            if (ask) {
                              ask = false;
                              unawaited(key.currentState!.revealIndex(20));
                            }
                            return own
                                ? SizedBox(
                                    height: 200,
                                    child: CustomScrollView(
                                      slivers: [list(key)],
                                    ),
                                  )
                                : CustomScrollView(
                                    shrinkWrap: true,
                                    physics:
                                        const NeverScrollableScrollPhysics(),
                                    slivers: [list(key)],
                                  );
                          },
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        setAsk(() => ask = true);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(phases, isNotEmpty);
        expect(phases, isNot(contains(SchedulerPhase.persistentCallbacks)));
        // s20's bottom at the page's bottom.
        expect(rectOf(tester, 's20').bottom, 600);
        expect(page.offset, own ? 100 : 540);
      });
    }

    testWidgets('a box that shows its descendants hears a scrolling reveal', (
      tester,
    ) async {
      // Not a viewport (it may lift or clip its child, as an app's view
      // does over a phone's keyboard): it hears where the item lands, in
      // the frame the list scrolls to it.
      final key = GlobalKey<MzSliverState>();
      final heard = <Rect?>[];
      await tester.pumpWidget(
        MaterialApp(
          home: _ShowOnScreenProbe(
            heard: heard,
            child: CustomScrollView(slivers: [list(key)]),
          ),
        ),
      );
      unawaited(key.currentState!.revealIndex(30));
      await tester.pump();
      // s30 lands at the viewport's bottom, 560..600.
      expect(heard, [const Rect.fromLTRB(0, 560, 800, 600)]);
      expect(rectOf(tester, 's30').bottom, 600);
    });

    testWidgets('the page scrolls with the duration of the reveal', (
      tester,
    ) async {
      final key = GlobalKey<MzSliverState>();
      final page = ScrollController();
      addTearDown(page.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: SingleChildScrollView(
            controller: page,
            child: CustomScrollView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              slivers: [list(key)],
            ),
          ),
        ),
      );
      unawaited(
        key.currentState!.revealIndex(
          30,
          duration: const Duration(milliseconds: 200),
        ),
      );
      // The page's animation starts after the frame, so its first tick is
      // the next frame's.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 100));
      expect(page.offset, inExclusiveRange(0, 640));
      await tester.pumpAndSettle();
      expect(page.offset, 640);
    });

    for (final header in [false, true]) {
      final chain = header ? ', under its own pinned header' : '';
      testWidgets('an item stays clear of a pinned app bar before the '
          'list$chain', (tester) async {
        // The bar collapses to 56 px. Its maxScrollObstructionExtent covers
        // the viewport's top, as in RenderViewportBase.getOffsetToReveal.
        final key = GlobalKey<MzSliverState>();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: CustomScrollView(
              controller: controller,
              slivers: [
                const SliverAppBar(
                  pinned: true,
                  expandedHeight: 200,
                  title: Text('bar'),
                ),
                list(key, header: header),
              ],
            ),
          ),
        );
        final top = header ? 96.0 : 56.0;
        unawaited(key.currentState!.revealIndex(60));
        await tester.pumpAndSettle();
        expect(rectOf(tester, 's60').bottom, 600);

        // Back up: the least distance puts the item below the bar.
        unawaited(key.currentState!.revealIndex(30));
        await tester.pumpAndSettle();
        expect(tester.getRect(find.byType(AppBar)).bottom, 56);
        expect(rectOf(tester, 's30').top, top);

        // An item in view below the bar does not move.
        final offset = controller.offset;
        unawaited(key.currentState!.revealIndex(31));
        await tester.pumpAndSettle();
        expect(controller.offset, offset);

        unawaited(key.currentState!.revealIndex(50, alignment: 0));
        await tester.pumpAndSettle();
        expect(rectOf(tester, 's50').top, top);
      });
    }

    testWidgets('a header pinned before the list in a sliver group counts', (
      tester,
    ) async {
      final key = GlobalKey<MzSliverState>();
      await tester.pumpWidget(
        MaterialApp(
          home: CustomScrollView(
            slivers: [
              SliverMainAxisGroup(
                slivers: [
                  const SliverAppBar(pinned: true, title: Text('bar')),
                  list(key),
                ],
              ),
            ],
          ),
        ),
      );
      unawaited(key.currentState!.revealIndex(60));
      await tester.pumpAndSettle();
      unawaited(key.currentState!.revealIndex(30));
      await tester.pumpAndSettle();
      expect(rectOf(tester, 's30').top, 56);
    });
  });

  testWidgets('a minimal reveal past unmeasured rows ends at the edge its '
      'first move picked', (tester) async {
    // Three sections of a header (40) and a subheader (30), both without a
    // declared extent, then 20 rows of 50: the headers measure smaller than
    // the list estimates them.
    final ids = <String>[];
    final kinds = <TestRowKind>[];
    final sections = <String?>[];
    for (var s = 0; s < 3; s++) {
      ids.addAll(['h$s', 's$s']);
      kinds.addAll([TestRowKind.header, TestRowKind.header]);
      sections.addAll([null, 'h$s']);
      for (var i = 0; i < 20; i++) {
        ids.add('i$s-$i');
        kinds.add(TestRowKind.item);
        sections.add('s$s');
      }
    }
    final key = GlobalKey<MzSliverState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              MzSliver(
                key: key,
                delegate: testIndexed(
                  itemCount: ids.length,
                  idAt: (i) => ids[i],
                  kindAt: (i) => kinds[i],
                  sectionIdAt: (i) => sections[i],
                  extentAt: (i) => kinds[i] == TestRowKind.item ? 50 : null,
                  itemBuilder: (_, i) => SizedBox(
                    height: kinds[i] == TestRowKind.header
                        ? (ids[i].startsWith('h') ? 40 : 30)
                        : 50,
                    child: Text(ids[i]),
                  ),
                  dataVersion: 1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    // Row i1-6, below the viewport: it lands at the bottom edge.
    unawaited(key.currentState!.revealIndex(30));
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.text('i1-6')).dy, 600);
  });

  group('an item longer than the band the pins leave', () {
    // A pinned header (40) over rows of 40, and row 20 is 700 tall: more
    // than the 560 the header leaves of the 600 viewport. A minimal reveal
    // aligns one of its edges with the band, and a repeated reveal keeps
    // it there.
    Future<(GlobalKey<MzSliverState>, ScrollController)> pump(
      WidgetTester tester,
    ) async {
      final key = GlobalKey<MzSliverState>();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: CustomScrollView(
            controller: controller,
            slivers: [
              MzSliver(
                key: key,
                delegate: testIndexed(
                  itemCount: 61,
                  idAt: (i) => 's$i',
                  kindAt: (i) => i == 0 ? TestRowKind.header : TestRowKind.item,
                  sectionIdAt: (i) => i == 0 ? null : 's0',
                  itemBuilder: (_, i) =>
                      SizedBox(height: i == 20 ? 700 : 40, child: Text('s$i')),
                ),
              ),
            ],
          ),
        ),
      );
      return (key, controller);
    }

    testWidgets('from above, it shows its bottom edge and stays', (
      tester,
    ) async {
      final (key, controller) = await pump(tester);
      unawaited(key.currentState!.revealIndex(20));
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(find.text('s20')).dy, 600);
      final landed = controller.position.pixels;
      unawaited(key.currentState!.revealIndex(20));
      await tester.pumpAndSettle();
      expect(controller.position.pixels, landed);
    });

    testWidgets('from below, it shows its top edge and stays', (tester) async {
      final (key, controller) = await pump(tester);
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pumpAndSettle();
      unawaited(key.currentState!.revealIndex(20));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('s20')).dy, 40);
      final landed = controller.position.pixels;
      unawaited(key.currentState!.revealIndex(20));
      await tester.pumpAndSettle();
      expect(controller.position.pixels, landed);
    });

    testWidgets('across the band, it shows its top edge and stays', (
      tester,
    ) async {
      final (key, controller) = await pump(tester);
      // Row 20 spans 800 to 1500 in the list: from 880 its top is under the
      // header and its bottom past the viewport.
      controller.jumpTo(880);
      await tester.pumpAndSettle();
      unawaited(key.currentState!.revealIndex(20));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('s20')).dy, 40);
      unawaited(key.currentState!.revealIndex(20));
      await tester.pumpAndSettle();
      expect(controller.position.pixels, 760);
    });
  });
}

/// Reveals that land in the frame they are asked in, whatever the list is
/// doing then.
void _inFrameRevealTests() {
  group('in the frame it is asked', () {
    // A list whose trailing sliver asks for a reveal while it builds: after
    // the list took its new data, before the frame lays it out.
    Widget host({
      required GlobalKey<MzSliverState> listKey,
      required ScrollController controller,
      required int itemCount,
      int? revealAt,
      double? alignment,
      Duration duration = Duration.zero,
      List<Widget> after = const [],
    }) => MaterialApp(
      home: CustomScrollView(
        controller: controller,
        slivers: [
          MzSliver(
            key: listKey,
            delegate: testIndexed(
              itemCount: itemCount,
              idAt: (i) => 's$i',
              extentAt: (_) => 40,
              itemBuilder: (_, i) => SizedBox(height: 40, child: Text('s$i')),
              dataVersion: itemCount,
            ),
          ),
          SliverToBoxAdapter(
            child: Builder(
              builder: (context) {
                if (revealAt case final index?) {
                  unawaited(
                    listKey.currentState!.revealIndex(
                      index,
                      alignment: alignment,
                      duration: duration,
                      curve: Curves.linear,
                    ),
                  );
                }
                return const SizedBox.shrink();
              },
            ),
          ),
          ...after,
        ],
      ),
    );

    testWidgets('a reveal asked with new data lands in that frame', (
      tester,
    ) async {
      final listKey = GlobalKey<MzSliverState>();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        host(listKey: listKey, controller: controller, itemCount: 100),
      );
      await tester.pumpWidget(
        host(
          listKey: listKey,
          controller: controller,
          itemCount: 1000,
          revealAt: 800,
          alignment: 0,
        ),
      );
      // No frame shows the new rows where the list was.
      expect(tester.getTopLeft(find.text('s800')).dy, 0);
      expect(controller.offset, 800 * 40);
    });

    // An animated reveal asked while the list's layout is pending starts
    // from that layout's target with that frame as its start, as one asked
    // between frames starts with the next frame: halfway through its
    // duration it is halfway there, and it lands at its end.
    for (final first in [false, true]) {
      testWidgets('an animated reveal asked with '
          '${first ? 'the first frame' : 'new data'} starts in that frame', (
        tester,
      ) async {
        final listKey = GlobalKey<MzSliverState>();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        if (!first) {
          await tester.pumpWidget(
            host(listKey: listKey, controller: controller, itemCount: 100),
          );
        }
        await tester.pumpWidget(
          host(
            listKey: listKey,
            controller: controller,
            itemCount: 1000,
            revealAt: 800,
            alignment: 0,
            duration: const Duration(milliseconds: 100),
          ),
        );
        expect(controller.offset, 0);
        // Animation starts post-frame so ScrollStartNotification never fires
        // during performLayout; the next frame is its t=0 tick.
        await tester.pump();
        expect(controller.offset, 0);
        await tester.pump(const Duration(milliseconds: 50));
        expect(controller.offset, closeTo(800 * 40 / 2, 0.01));
        await tester.pump(const Duration(milliseconds: 50));
        expect(controller.offset, 800 * 40);
        expect(tester.getTopLeft(find.text('s800')).dy, 0);
        await tester.pumpAndSettle();
        expect(controller.offset, 800 * 40);
      });
    }

    // The animation starts right after the list's layout frame so no
    // ScrollNotification (start or update) fires during performLayout().
    testWidgets('an animated reveal asked in a layout callback starts in '
        'that frame, and scrolls nothing in that layout', (tester) async {
      final listKey = GlobalKey<MzSliverState>();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final phases = <SchedulerPhase>[];
      var ask = false;
      late StateSetter setAsk;
      await tester.pumpWidget(
        MaterialApp(
          home: NotificationListener<ScrollNotification>(
            onNotification: (_) {
              phases.add(SchedulerBinding.instance.schedulerPhase);
              return false;
            },
            child: StatefulBuilder(
              builder: (context, setState) {
                setAsk = setState;
                return LayoutBuilder(
                  builder: (context, constraints) {
                    if (ask) {
                      ask = false;
                      unawaited(
                        listKey.currentState!.revealIndex(
                          500,
                          alignment: 0,
                          duration: const Duration(milliseconds: 100),
                          curve: Curves.linear,
                        ),
                      );
                    }
                    return CustomScrollView(
                      controller: controller,
                      slivers: [
                        MzSliver(
                          key: listKey,
                          delegate: testIndexed(
                            itemCount: 1000,
                            idAt: (i) => 's$i',
                            extentAt: (_) => 40,
                            itemBuilder: (_, i) =>
                                SizedBox(height: 40, child: Text('s$i')),
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ),
      );
      setAsk(() => ask = true);
      await tester.pump();
      expect(controller.offset, 0);
      await tester.pump();
      expect(controller.offset, 0);
      await tester.pump(const Duration(milliseconds: 50));
      expect(controller.offset, closeTo(500 * 40 / 2, 0.01));
      await tester.pump(const Duration(milliseconds: 50));
      expect(controller.offset, 500 * 40);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(phases, isNotEmpty);
      expect(phases, isNot(contains(SchedulerPhase.persistentCallbacks)));
      expect(tester.getTopLeft(find.text('s500')).dy, 0);
    });

    testWidgets('a reveal asked in the first frame shows the item in it', (
      tester,
    ) async {
      final listKey = GlobalKey<MzSliverState>();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        host(
          listKey: listKey,
          controller: controller,
          itemCount: 1000,
          revealAt: 500,
          alignment: 0.5,
        ),
      );
      expect(tester.getTopLeft(find.text('s500')).dy, 280);
    });

    testWidgets('a reveal asked in the first frame stays in the scroll range', (
      tester,
    ) async {
      // The scroll range is not known before the first layout: the target
      // is kept within this list's own, so the view does not spring back.
      final listKey = GlobalKey<MzSliverState>();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        host(
          listKey: listKey,
          controller: controller,
          itemCount: 1000,
          revealAt: 999,
          alignment: 0,
        ),
      );
      expect(controller.offset, 1000 * 40 - 600);
      expect(tester.getBottomLeft(find.text('s999')).dy, 600);
      await tester.pumpAndSettle();
      expect(controller.offset, 1000 * 40 - 600);
    });

    testWidgets('a reveal asked during a scroll animation lands in the frame '
        'the animation ends', (tester) async {
      final listKey = GlobalKey<MzSliverState>();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        host(listKey: listKey, controller: controller, itemCount: 1000),
      );

      controller.animateTo(
        400,
        duration: const Duration(milliseconds: 100),
        curve: Curves.linear,
      );
      await tester.pump();
      unawaited(listKey.currentState!.revealIndex(700));
      await tester.pump(const Duration(milliseconds: 50));
      // The animation plays out first.
      expect(controller.offset, inExclusiveRange(0, 400));
      // The frame whose tick ends the animation.
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.text('s700'), findsOneWidget);
      final rect = tester.getRect(find.text('s700'));
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(600));
    });

    // New rows that settle the fling's last, slow frames end it inside the
    // viewport's layout, after the list laid out, where no scroll may start:
    // the animation starts with that frame as its start, so in the frames
    // after it is as far as one asked as the fling ended would be.
    testWidgets('an animated reveal waiting for a fling that a layout ends '
        'starts with that frame', (tester) async {
      final listKey = GlobalKey<MzSliverState>();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        host(listKey: listKey, controller: controller, itemCount: 1000),
      );
      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, -300),
        1500,
      );
      final position = controller.position;
      final tolerance = position.physics.toleranceFor(position).velocity;
      bool slowFling() =>
          position.activity is BallisticScrollActivity &&
          position.activity!.velocity.abs() < tolerance;
      for (var i = 0; i < 600 && !slowFling(); i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(slowFling(), isTrue);
      unawaited(
        listKey.currentState!.revealIndex(
          5,
          alignment: 0,
          duration: const Duration(milliseconds: 100),
          curve: Curves.linear,
        ),
      );
      await tester.pumpWidget(
        host(listKey: listKey, controller: controller, itemCount: 1100),
      );
      // The fling ended in that frame's layout, and the reveal's animation
      // began right after the frame (so ScrollStartNotification never fires
      // during performLayout).
      expect(position.activity, isA<DrivenScrollActivity>());
      final start = controller.offset;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(controller.offset, closeTo(start + (5 * 40 - start) / 2, 0.01));
      await tester.pumpAndSettle();
      expect(controller.offset, 5 * 40);
    });

    testWidgets('a reveal asked during a drag lands once the finger lifts', (
      tester,
    ) async {
      final listKey = GlobalKey<MzSliverState>();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        host(listKey: listKey, controller: controller, itemCount: 1000),
      );
      final gesture = await tester.startGesture(const Offset(400, 300));
      await gesture.moveBy(const Offset(0, -40));
      await tester.pump();
      await gesture.moveBy(const Offset(0, -40));
      await tester.pump();
      unawaited(listKey.currentState!.revealIndex(700));
      await tester.pump(const Duration(seconds: 1));
      // Held still: the drag is not over.
      expect(find.text('s700'), findsNothing);
      await gesture.up();
      // A reveal without an animation, whose scroll ended where the list
      // may not know it can move (a viewport's layout ends a fling too),
      // jumps after the frame, and lands in the next.
      await tester.pump();
      await tester.pump();
      expect(find.text('s700'), findsOneWidget);
    });

    testWidgets('a finger that lands while a reveal waits for a scroll '
        'animation takes the scroll: the reveal gives way', (tester) async {
      final listKey = GlobalKey<MzSliverState>();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          // A sideways swipe is not the list's: its vertical drag gives up
          // the pointer after the finger took hold.
          home: GestureDetector(
            onHorizontalDragUpdate: (_) {},
            child: CustomScrollView(
              controller: controller,
              slivers: [
                MzSliver(
                  key: listKey,
                  delegate: testIndexed(
                    itemCount: 200,
                    idAt: (i) => 'r$i',
                    extentAt: (_) => 40,
                    itemBuilder: (_, i) => Text('row $i'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      controller.animateTo(
        3000,
        duration: const Duration(seconds: 1),
        curve: Curves.linear,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final caught = controller.offset;
      unawaited(listKey.currentState!.revealIndex(0));
      // The finger's hold ends the animation, inside the call that takes
      // hold: the reveal moved the list there, under the finger.
      await tester.dragFrom(const Offset(100, 300), const Offset(200, 0));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(controller.offset, caught);
    });

    testWidgets('a list in a page scrolls the page after the frame', (
      tester,
    ) async {
      // The list's 300 px viewport starts 500 px down a 600 px page: its
      // bottom 200 px are below the page's fold.
      final listKey = GlobalKey<MzSliverState>();
      final page = ScrollController();
      addTearDown(page.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: CustomScrollView(
            controller: page,
            slivers: [
              const SliverToBoxAdapter(child: SizedBox(height: 500)),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 300,
                  child: CustomScrollView(
                    slivers: [
                      MzSliver(
                        key: listKey,
                        delegate: testIndexed(
                          itemCount: 100,
                          idAt: (i) => 's$i',
                          extentAt: (_) => 40,
                          itemBuilder: (_, i) =>
                              SizedBox(height: 40, child: Text('s$i')),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 800)),
            ],
          ),
        ),
      );
      unawaited(listKey.currentState!.revealIndex(50, alignment: 1));
      await tester.pump();
      // s50 sits at the list's bottom, 760..800 in the page: the page
      // scrolls it up to the fold after the frame the list moves in (a
      // layout moves only its own viewport), and shows it in the next.
      expect(page.offset, 200);
      await tester.pump();
      expect(tester.getRect(find.text('s50')).bottom, 600);
    });

    testWidgets('a list in a page whose rows measure otherwise than '
        'estimated still shows the item', (tester) async {
      // Rows of 30 and 150 px without a declared extent: the item's place
      // at the list's end is known only once the rows before it measure.
      final listKey = GlobalKey<MzSliverState>();
      final page = ScrollController();
      addTearDown(page.dispose);
      double height(int i) => i % 4 == 0 ? 150 : 30;
      await tester.pumpWidget(
        MaterialApp(
          home: CustomScrollView(
            controller: page,
            slivers: [
              const SliverToBoxAdapter(child: SizedBox(height: 500)),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 300,
                  child: CustomScrollView(
                    slivers: [
                      MzSliver(
                        key: listKey,
                        delegate: testIndexed(
                          itemCount: 100,
                          idAt: (i) => 's$i',
                          itemBuilder: (_, i) =>
                              SizedBox(height: height(i), child: Text('s$i')),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 800)),
            ],
          ),
        ),
      );
      unawaited(listKey.currentState!.revealIndex(98, alignment: 0));
      // The list measures its rows in the first frame; the page, whose
      // offset that frame took before the list measured, follows as the
      // next frame starts.
      await tester.pump();
      await tester.pump();
      final rect = tester.getRect(find.text('s98'));
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(600));
    });
  });

  for (final alignment in [0.0, 1.0, null]) {
    testWidgets('a reveal near the end of rows that measure shorter stops '
        'at the end, in its frame (alignment $alignment)', (tester) async {
      // The reveal corrects the scroll offset as the rows it builds
      // measure; the last of them, shorter than the estimate, moved the
      // end up past the position, which then sprang back for frames with a
      // blank under the last row.
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final key = GlobalKey<MzSliverState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 200,
              height: 300,
              child: CustomScrollView(
                controller: controller,
                slivers: [
                  MzSliver(
                    key: key,
                    delegate: testIndexed(
                      itemCount: 2000,
                      idAt: (i) => '$i',
                      itemBuilder: (_, i) => SizedBox(
                        height: i >= 1960 ? 20 : 30.0 + (i % 4) * 15,
                        child: Text('r$i'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      unawaited(key.currentState!.revealIndex(1999, alignment: alignment));
      await tester.pump();
      final position = controller.position;
      expect(position.pixels, closeTo(position.maxScrollExtent, 0.01));
      expect(tester.getRect(find.text('r1999')).bottom, closeTo(300, 0.01));
    });
  }
}

/// Records the rects its descendants ask it to show.
class _ShowOnScreenProbe extends SingleChildRenderObjectWidget {
  const _ShowOnScreenProbe({required this.heard, super.child});

  final List<Rect?> heard;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderShowOnScreenProbe(heard);
}

class _RenderShowOnScreenProbe extends RenderProxyBox {
  _RenderShowOnScreenProbe(this.heard);

  final List<Rect?> heard;

  @override
  void showOnScreen({
    RenderObject? descendant,
    Rect? rect,
    Duration duration = Duration.zero,
    Curve curve = Curves.ease,
  }) {
    heard.add(
      rect == null || descendant == null
          ? null
          : MatrixUtils.transformRect(descendant.getTransformTo(this), rect),
    );
    super.showOnScreen(
      descendant: descendant,
      rect: rect,
      duration: duration,
      curve: curve,
    );
  }
}

// ---- reveal outer pins ----

// revealIndex under slivers pinned outside the list: a pinned
// SliverAppBar (also one that collapses), a PinnedHeaderSliver, and a
// SliverMainAxisGroup parent that pins its own header. The revealed row
// lands clear of every pin, the outer ones and the list's own.

// The list's own controller, from the list found by type.

const _extent = 40.0;
const _height = 600.0;

/// 100 rows; with [header] the first is a pinned header over the rest.
MzSliver _list({bool header = false, String prefix = 'r'}) => MzSliver.builder(
  key: ValueKey('list $prefix'),
  itemCount: 100,
  itemKindBuilder: (i) => header && i == 0
      ? const MzSliverItemKind.header(level: 0)
      : MzSliverItemKind.item,
  // The header measures (30); the rows declare their extent.
  itemExtentBuilder: (i) => header && i == 0 ? null : _extent,
  itemBuilder: (_, i) => SizedBox(
    key: ValueKey('$prefix$i'),
    height: header && i == 0 ? 30 : _extent,
    child: Text('r$i'),
  ),
);

Rect _row(WidgetTester tester, int i) =>
    tester.getRect(find.byKey(ValueKey('r$i')));

Future<void> _reveal(
  WidgetTester tester,
  int index, {
  double? alignment,
  Finder? list,
}) async {
  final state = tester.state<MzSliverState>(list ?? find.byType(MzSliver));
  var landed = false;
  unawaited(
    state.revealIndex(index, alignment: alignment).then((_) => landed = true),
  );
  await tester.pumpAndSettle();
  expect(landed, isTrue, reason: 'the reveal of $index completes');
}

void _revealOuterPinsTests() {
  late ScrollController controller;
  setUp(() => controller = ScrollController());
  tearDown(() => controller.dispose());

  Future<void> pump(WidgetTester tester, List<Widget> slivers) =>
      tester.pumpWidget(
        testHost(slivers, controller: controller, width: 300, height: _height),
      );

  group('pinned SliverAppBar', () {
    testWidgets('a row above the view lands below the bar', (tester) async {
      await pump(tester, [
        const SliverAppBar(pinned: true, title: Text('bar')),
        _list(),
      ]);
      controller.jumpTo(2000);
      await tester.pump();
      await _reveal(tester, 10);
      expect(_row(tester, 10).top, moreOrLessEquals(kToolbarHeight));
    });

    testWidgets('a row below the view lands at the bottom edge', (
      tester,
    ) async {
      await pump(tester, [
        const SliverAppBar(pinned: true, title: Text('bar')),
        _list(),
      ]);
      await _reveal(tester, 60);
      expect(_row(tester, 60).bottom, moreOrLessEquals(_height));
    });

    testWidgets('alignment 0 puts the row right under the collapsed bar', (
      tester,
    ) async {
      await pump(tester, [
        const SliverAppBar(
          pinned: true,
          expandedHeight: 200,
          flexibleSpace: FlexibleSpaceBar(title: Text('bar')),
        ),
        _list(),
      ]);
      await _reveal(tester, 40, alignment: 0);
      // The bar collapsed on the way; the row is under its toolbar.
      expect(
        tester.getSize(find.byType(AppBar)).height,
        moreOrLessEquals(kToolbarHeight),
      );
      expect(_row(tester, 40).top, moreOrLessEquals(kToolbarHeight));
    });

    testWidgets("and the list's own pinned header: the row lands below "
        'both', (tester) async {
      await pump(tester, [
        const SliverAppBar(pinned: true, title: Text('bar')),
        _list(header: true),
      ]);
      controller.jumpTo(2000);
      await tester.pump();
      await _reveal(tester, 10);
      expect(_row(tester, 0).top, moreOrLessEquals(kToolbarHeight));
      expect(_row(tester, 10).top, moreOrLessEquals(kToolbarHeight + 30));
    });
  });

  group('PinnedHeaderSliver', () {
    testWidgets('a row above the view lands below the pinned header', (
      tester,
    ) async {
      await pump(tester, [
        const PinnedHeaderSliver(child: SizedBox(height: 50)),
        _list(header: true),
      ]);
      controller.jumpTo(2000);
      await tester.pump();
      await _reveal(tester, 10);
      expect(_row(tester, 0).top, moreOrLessEquals(50));
      expect(_row(tester, 10).top, moreOrLessEquals(80));
    });

    testWidgets('alignment 0.5 centers the row in the band the pins leave', (
      tester,
    ) async {
      await pump(tester, [
        const PinnedHeaderSliver(child: SizedBox(height: 50)),
        _list(),
      ]);
      await _reveal(tester, 50, alignment: 0.5);
      // The band runs from 50 to 600: the row's top sits halfway along
      // what is left of it.
      expect(
        _row(tester, 50).top,
        moreOrLessEquals(50 + (_height - 50 - _extent) / 2),
      );
    });
  });

  group('SliverMainAxisGroup parent', () {
    testWidgets("the group's pinned header and the list's pin both hold the "
        'row clear', (tester) async {
      await pump(tester, [
        SliverMainAxisGroup(
          slivers: [
            const PinnedHeaderSliver(child: SizedBox(height: 50)),
            _list(header: true),
          ],
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 2000)),
      ]);
      controller.jumpTo(3000);
      await tester.pump();
      await _reveal(tester, 10);
      expect(_row(tester, 0).top, moreOrLessEquals(50));
      expect(_row(tester, 10).top, moreOrLessEquals(80));
    });

    testWidgets('a pinned app bar before the group counts too', (tester) async {
      await pump(tester, [
        const SliverAppBar(pinned: true, title: Text('bar')),
        SliverMainAxisGroup(
          slivers: [
            const PinnedHeaderSliver(child: SizedBox(height: 50)),
            _list(),
          ],
        ),
        SliverMainAxisGroup(
          slivers: [
            const PinnedHeaderSliver(child: SizedBox(height: 20)),
            _list(prefix: 's'),
          ],
        ),
      ]);
      // A row of the first group's list, from the far end of the second.
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pump();
      // Scrolled past, the list is offstage.
      final first = find.byKey(const ValueKey('list r'), skipOffstage: false);
      await _reveal(tester, 30, list: first);
      expect(_row(tester, 30).top, moreOrLessEquals(kToolbarHeight + 50));
    });
  });

  group('maxAnimatedViewports', () {
    testWidgets(
      'caps long forward & backward animated jumps without middle builds',
      (tester) async {
        tester.view
          ..physicalSize = const Size(400, 600)
          ..devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final sliverKey = GlobalKey<MzSliverState>();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        var builds = 0;

        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: CustomScrollView(
              controller: controller,
              slivers: [
                MzSliver.builder(
                  key: sliverKey,
                  itemCount: 5000,
                  itemBuilder: (context, index) {
                    builds++;
                    final h = 60.0 + (index % 5) * 20.0;
                    return SizedBox(height: h, child: Text('row $index'));
                  },
                ),
              ],
            ),
          ),
        );
        await tester.pump();

        // Long forward jump: 0 -> 2500 with 3-viewport cap.
        builds = 0;
        final forward = sliverKey.currentState!.revealIndex(
          2500,
          alignment: 0.25,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          maxAnimatedViewports: 3,
        );
        await tester.pumpAndSettle();
        await forward;

        expect(find.text('row 2500'), findsOneWidget);
        expect(builds, lessThan(60));
        final row2500 = tester.getRect(
          find
              .ancestor(
                of: find.text('row 2500'),
                matching: find.byType(SizedBox),
              )
              .first,
        );
        expect(
          row2500.top,
          moreOrLessEquals(0.25 * (600.0 - row2500.height), epsilon: 1),
        );

        // Long backward jump: 2500 -> 50 with 3-viewport cap.
        builds = 0;
        final backward = sliverKey.currentState!.revealIndex(
          50,
          alignment: 0,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          maxAnimatedViewports: 3,
        );
        await tester.pumpAndSettle();
        await backward;

        expect(find.text('row 50'), findsOneWidget);
        expect(builds, lessThan(60));
        final row50 = tester.getRect(
          find
              .ancestor(
                of: find.text('row 50'),
                matching: find.byType(SizedBox),
              )
              .first,
        );
        expect(row50.top, moreOrLessEquals(0, epsilon: 1));
      },
    );

    testWidgets('short animated jump within cap does not teleport', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(400, 600)
        ..devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final sliverKey = GlobalKey<MzSliverState>();
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: CustomScrollView(
            controller: controller,
            slivers: [
              MzSliver.builder(
                key: sliverKey,
                itemCount: 200,
                itemExtent: 50,
                itemBuilder: (_, index) => Text('row $index'),
              ),
            ],
          ),
        ),
      );
      await tester.pump();

      // Target is 1000px away (< 3 * 600 = 1800px), so animation starts at 0.
      final future = sliverKey.currentState!.revealIndex(
        20,
        alignment: 0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.linear,
        maxAnimatedViewports: 3,
      );
      await tester.pump(); // starts animation in post-frame callback
      await tester.pump(); // t = 0 tick
      expect(controller.offset, closeTo(0, 1));
      await tester.pump(const Duration(milliseconds: 150));
      expect(controller.offset, closeTo(500, 60));
      await tester.pumpAndSettle();
      await future;
      expect(controller.offset, moreOrLessEquals(1000, epsilon: 1));
    });

    testWidgets('works with reverse scroll view and pinned headers', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(400, 600)
        ..devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final sliverKey = GlobalKey<MzSliverState>();
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: CustomScrollView(
            controller: controller,
            reverse: true,
            slivers: [
              MzSliver.builder(
                key: sliverKey,
                itemCount: 2000,
                itemExtent: 60,
                itemKindBuilder: (i) => i % 50 == 0
                    ? const MzSliverItemKind.header(level: 0)
                    : MzSliverItemKind.item,
                itemBuilder: (_, index) => Text('msg $index'),
              ),
            ],
          ),
        ),
      );
      await tester.pump();

      final future = sliverKey.currentState!.revealIndex(
        1025,
        alignment: 0.5,
        duration: const Duration(milliseconds: 300),
        maxAnimatedViewports: 2,
      );
      await tester.pumpAndSettle();
      await future;

      expect(find.text('msg 1025'), findsOneWidget);
    });

    testWidgets('ensureVisible forwards maxAnimatedViewports and asserts', (
      tester,
    ) async {
      final sliverKey = GlobalKey<MzSliverState>();
      BuildContext? row0Context;

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: CustomScrollView(
            slivers: [
              MzSliver.builder(
                key: sliverKey,
                itemCount: 10,
                itemExtent: 50,
                itemBuilder: (context, index) {
                  if (index == 0) row0Context = context;
                  return Text('row $index');
                },
              ),
            ],
          ),
        ),
      );
      await tester.pump();

      final ensured = sliverKey.currentState!.ensureVisible(
        row0Context!,
        duration: const Duration(milliseconds: 200),
        maxAnimatedViewports: 3,
      );
      await tester.pumpAndSettle();
      await ensured;

      for (final bad in [0.0, -1.0, double.nan, double.infinity]) {
        expect(
          () => sliverKey.currentState!.revealIndex(
            0,
            duration: const Duration(milliseconds: 100),
            maxAnimatedViewports: bad,
          ),
          throwsAssertionError,
        );
        expect(
          () => sliverKey.currentState!.ensureVisible(
            row0Context!,
            duration: const Duration(milliseconds: 100),
            maxAnimatedViewports: bad,
          ),
          throwsAssertionError,
        );
      }
    });
  });
}
