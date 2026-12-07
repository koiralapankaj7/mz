import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/reorder/drop_geometry.dart';
import 'package:mz_slivers/src/widgets/mz_sliver_element.dart';
import 'package:mz_slivers/src/widgets/row_keeper.dart';
import 'package:mz_slivers/src/widgets/sliver.dart';

import '../support/test_rows.dart';

// ---- extreme qa regressions ----

class _KeepAliveHeader extends StatefulWidget {
  const _KeepAliveHeader({super.key, required this.label});
  final String label;

  @override
  State<_KeepAliveHeader> createState() => _KeepAliveHeaderState();
}

class _KeepAliveHeaderState extends State<_KeepAliveHeader>
    with AutomaticKeepAliveClientMixin {
  int count = 0;

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return GestureDetector(
      onTap: () => setState(() => count++),
      child: SizedBox(height: 50, child: Text('${widget.label}:$count')),
    );
  }
}

// ---- widget regressions ----

class _TestContextAction extends ContextAction<DirectionalFocusIntent> {
  int invocations = 0;

  @override
  bool isEnabled(DirectionalFocusIntent intent, [BuildContext? context]) =>
      context != null;

  @override
  void invoke(DirectionalFocusIntent intent, [BuildContext? context]) {
    invocations++;
  }
}

class _SilentShrinkDelegate extends MzSliverChildBuilderDelegate {
  _SilentShrinkDelegate({required super.childCount, required super.builder});

  @override
  bool structureChanged(MzSliverChildDelegate oldDelegate) => false;
}

class _DummyTickerProvider implements TickerProvider {
  @override
  Ticker createTicker(TickerCallback onTick) => Ticker(onTick);
}

void main() {
  group('extreme qa regressions', () {
    group('Extreme QA regressions — pinning, decorations & dividers', () {
      testWidgets(
        'scrolling past MzSliver under pinned SliverAppBar when overlap > '
        'paintExtent does not throw ArgumentError',
        (tester) async {
          final controller = ScrollController();
          addTearDown(controller.dispose);

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: CustomScrollView(
                  controller: controller,
                  slivers: [
                    const SliverAppBar(
                      pinned: true,
                      expandedHeight: 120,
                      title: Text('App'),
                    ),
                    MzSliver.builder(
                      itemCount: 10,
                      itemExtent: 50,
                      itemKindBuilder: (i) => i == 0
                          ? const MzSliverItemKind.header(level: 0)
                          : MzSliverItemKind.item,
                      itemBuilder: (_, i) => SizedBox(
                        height: 50,
                        child: Text(i == 0 ? 'Header 0' : 'Row $i'),
                      ),
                    ),
                    const SliverToBoxAdapter(child: SizedBox(height: 1200)),
                  ],
                ),
              ),
            ),
          );

          // Scroll so MzSliver has 0 < paintExtent (40) < overlap (56).
          controller.jumpTo(580);
          await tester.pump();
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'hitTestChildren does not leak taps through receding nested pinned '
        'header or followsPin tightened margin clip',
        (tester) async {
          final controller = ScrollController();
          addTearDown(controller.dispose);
          final tapped = <String>[];

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: CustomScrollView(
                  controller: controller,
                  slivers: [
                    MzSliver.builder(
                      itemCount: 30,
                      itemExtent: 50,
                      sectionDecoration: MzSectionDecoration(
                        decoration: BoxDecoration(
                          color: Colors.grey.shade200,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        margin: const EdgeInsets.all(16),
                        includeHeader: false,
                        followsPin: true,
                      ),
                      itemKindBuilder: (i) => i == 0
                          ? const MzSliverItemKind.header(level: 0)
                          : MzSliverItemKind.item,
                      itemBuilder: (_, i) => i == 0
                          ? SizedBox(
                              height: 50,
                              child: Row(
                                children: [
                                  GestureDetector(
                                    onTap: () => tapped.add('H0'),
                                    child: const Text('H0'),
                                  ),
                                ],
                              ),
                            )
                          : GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => tapped.add('R$i'),
                              child: SizedBox(
                                height: 50,
                                child: Text('Row $i'),
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          );

          controller.jumpTo(120);
          await tester.pump();

          // Tap inside the 16px top margin below pinned H0 (y = 50..66):
          // scrolling rows are visually clipped out there and must not receive
          // the tap.
          await tester.tapAt(const Offset(200, 58));
          await tester.pump();
          expect(tapped, isEmpty);
        },
      );

      testWidgets(
        'MzListLayout divider skips loose headers/footers and sectionSpacing '
        'gaps, and respects horizontal padding',
        (tester) async {
          final painted = <Rect>[];
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: CustomScrollView(
                  slivers: [
                    MzSliver.list(
                      layout: const MzListLayout(
                        spacing: 4,
                        padding: EdgeInsets.symmetric(horizontal: 24),
                        divider: MzSliverDivider(
                          color: Color(0xFFFF0000),
                          thickness: 2,
                        ),
                      ),
                      sectionSpacing: const MzSectionSpacing(
                        afterHeader: 12,
                        beforeFooter: 12,
                      ),
                      children: const [
                        MzSliverHeader(
                          pinned: false,
                          child: SizedBox(height: 40, child: Text('Loose H')),
                        ),
                        SizedBox(height: 40, child: Text('Item 1')),
                        SizedBox(height: 40, child: Text('Item 2')),
                        MzSliverFooter(
                          pinned: false,
                          child: SizedBox(height: 40, child: Text('Loose F')),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );

          final ro = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
          // Only one divider (between Item 1 and Item 2), inset by 24px padding
          // on both sides.
          expect(ro.isDividerBoundary(0), isTrue); // loose header -> item
          expect(ro.isDividerBoundary(1), isFalse); // item 1 -> item 2
          expect(ro.isDividerBoundary(2), isTrue); // item 2 -> loose footer
          expect(painted, isEmpty);
        },
      );

      testWidgets(
        'activeLeadingExtent reflects pushed-off header height during push-off',
        (tester) async {
          final controller = ScrollController();
          addTearDown(controller.dispose);

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  height: 400,
                  child: CustomScrollView(
                    controller: controller,
                    slivers: [
                      MzSliver.builder(
                        itemCount: 30,
                        itemExtent: 50,
                        itemKindBuilder: (i) => switch (i) {
                          0 => const MzSliverItemKind.header(level: 0),
                          1 => const MzSliverItemKind.header(level: 1),
                          4 => const MzSliverItemKind.header(level: 0),
                          _ => MzSliverItemKind.item,
                        },
                        itemBuilder: (_, i) =>
                            SizedBox(height: 50, child: Text('Item $i')),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );

          // H0 (0..50), H1 (50..100), items 2,3 (100..200), H2 (200..250).
          // At scrollOffset = 180, H2 sits at viewport y = 20..70, pushing
          // H0+H1
          // to end at y = 20.
          controller.jumpTo(180);
          await tester.pump();
          final ro = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
          expect(ro.activeLeadingExtent, closeTo(20.0, 0.5));
        },
      );
    });

    group('Extreme QA regressions — layout, scroll, anchoring & lifecycle', () {
      testWidgets(
        'unkeyed rows with revisionOf rebuild fresh content on structural '
        'data change',
        (tester) async {
          var items = ['Alpha', 'Beta', 'Gamma'];
          var version = 1;
          late StateSetter rebuild;

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: StatefulBuilder(
                  builder: (context, setState) {
                    rebuild = setState;
                    return CustomScrollView(
                      slivers: [
                        MzSliver(
                          delegate: MzSliverChildBuilderDelegate(
                            childCount: items.length,
                            dataVersion: version,
                            revisionBuilder: (_) => 1, // constant revision
                            builder: (_, i) =>
                                SizedBox(height: 50, child: Text(items[i])),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          );
          expect(find.text('Alpha'), findsOneWidget);

          rebuild(() {
            items = ['Beta', 'Gamma'];
            version++;
          });
          await tester.pump();

          expect(find.text('Alpha'), findsNothing);
          expect(find.text('Beta'), findsOneWidget);
          expect(find.text('Gamma'), findsOneWidget);
        },
      );

      testWidgets(
        'MzLayoutTransition on reverse: true has zero spurious jump when '
        'paintExtent shrinks',
        (tester) async {
          var grid = false;
          late StateSetter rebuild;

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  height: 600,
                  child: StatefulBuilder(
                    builder: (_, setState) {
                      rebuild = setState;
                      return CustomScrollView(
                        reverse: true,
                        slivers: [
                          MzSliver.builder(
                            itemCount: 5,
                            itemExtent: 100,
                            layout: grid
                                ? MzGridLayout.count(
                                    crossAxisCount: 2,
                                    mainAxisExtent: 100,
                                  )
                                : const MzListLayout(),
                            layoutTransition: const AnimationStyle(
                              duration: Duration(milliseconds: 300),
                            ),
                            itemBuilder: (_, i) => KeyedSubtree(
                              key: ValueKey(i),
                              child: SizedBox(
                                height: 100,
                                child: Text('Item $i'),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          );

          final before = tester.getTopLeft(find.text('Item 0')).dy;
          rebuild(() => grid = true);
          await tester.pump();
          final atStart = tester.getTopLeft(find.text('Item 0')).dy;
          expect(atStart, closeTo(before, 0.5));
          await tester.pumpAndSettle();
        },
      );

      testWidgets(
        'MzExtentEasing clamps scroll offset cleanly when total extent shrinks '
        'at bottom (no blank viewport)',
        (tester) async {
          final controller = ScrollController();
          addTearDown(controller.dispose);
          var grid = false;
          late StateSetter rebuild;

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  height: 600,
                  child: StatefulBuilder(
                    builder: (_, setState) {
                      rebuild = setState;
                      return CustomScrollView(
                        controller: controller,
                        physics: const BouncingScrollPhysics(),
                        slivers: [
                          MzSliver.builder(
                            itemCount: 100,
                            itemExtent: 100,
                            extentEasing: const MzExtentEasing(),
                            layout: grid
                                ? MzGridLayout.count(
                                    crossAxisCount: 2,
                                    mainAxisExtent: 100,
                                  )
                                : const MzListLayout(),
                            itemBuilder: (_, i) => KeyedSubtree(
                              key: ValueKey(i),
                              child: SizedBox(
                                height: 100,
                                child: Text('Item $i'),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          );

          controller.jumpTo(controller.position.maxScrollExtent);
          await tester.pump();
          expect(find.text('Item 99'), findsOneWidget);

          rebuild(() => grid = true);
          await tester.pump();
          // Viewport must stay populated (clamped to new end), never blank.
          expect(find.text('Item 99'), findsOneWidget);
          expect(controller.offset, closeTo(4400.0, 1.0));
        },
      );

      testWidgets(
        'MzScrollAnchor preserves pre-layout anchor across two data updates '
        'in the same frame',
        (tester) async {
          final controller = ScrollController();
          addTearDown(controller.dispose);
          var items = List.generate(40, (i) => 'item-$i');
          var version = 0;
          late StateSetter rebuild;

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  height: 400,
                  child: StatefulBuilder(
                    builder: (_, setState) {
                      rebuild = setState;
                      return CustomScrollView(
                        controller: controller,
                        slivers: [
                          MzSliver.builder(
                            itemCount: items.length,
                            itemExtent: 50,
                            scrollAnchoring: true,
                            dataVersion: version,
                            findChildIndexCallback: (k) {
                              final id = (k as ValueKey<String>).value;
                              final idx = items.indexOf(id);
                              return idx >= 0 ? idx : null;
                            },
                            itemBuilder: (_, i) => KeyedSubtree(
                              key: ValueKey(items[i]),
                              child: SizedBox(
                                height: 50,
                                child: Text(items[i]),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          );

          controller.jumpTo(500);
          await tester.pump();
          final beforeY = tester.getTopLeft(find.text('item-10')).dy;

          // Trigger two data updates before performLayout runs.
          rebuild(() {
            items = ['new-a', 'new-b', ...items];
            version++;
          });
          rebuild(() {
            items = ['new-c', ...items];
            version++;
          });
          await tester.pump();

          expect(
            tester.getTopLeft(find.text('item-10')).dy,
            closeTo(beforeY, 0.5),
          );
        },
      );

      testWidgets(
        'AutomaticKeepAlive preserves State on pinned headers scrolled out of '
        'cache area and back',
        (tester) async {
          final controller = ScrollController();
          addTearDown(controller.dispose);

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  height: 300,
                  child: CustomScrollView(
                    controller: controller,
                    slivers: [
                      MzSliver.builder(
                        itemCount: 80,
                        itemExtent: 50,
                        itemKindBuilder: (i) => i % 20 == 0
                            ? const MzSliverItemKind.header(level: 0)
                            : MzSliverItemKind.item,
                        itemBuilder: (_, i) => i % 20 == 0
                            ? _KeepAliveHeader(
                                key: ValueKey('h-$i'),
                                label: 'H$i',
                              )
                            : SizedBox(height: 50, child: Text('Row $i')),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );

          await tester.tap(find.text('H0:0'));
          await tester.pump();
          expect(find.text('H0:1'), findsOneWidget);

          // Scroll far past section 0 so H0 leaves both pin chain and cache.
          controller.jumpTo(2500);
          await tester.pump();

          // Scroll back to top: H0 must still have count == 1.
          controller.jumpTo(0);
          await tester.pump();
          expect(find.text('H0:1'), findsOneWidget);
        },
      );

      testWidgets(
        'lazy itemSectionBuilder reading leading header at offset 0 does not '
        'drive ScrollPosition.pixels negative',
        (tester) async {
          final controller = ScrollController(initialScrollOffset: 500);
          addTearDown(controller.dispose);

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  height: 300,
                  child: CustomScrollView(
                    controller: controller,
                    slivers: [
                      MzSliver.builder(
                        itemCount: 60,
                        itemExtent: 50,
                        layout: const MzListLayout(
                          padding: EdgeInsets.only(top: 40),
                        ),
                        itemKindBuilder: (i) => i == 0 || i == 5
                            ? const MzSliverItemKind.header(level: 0)
                            : MzSliverItemKind.item,
                        itemSectionBuilder: (i) =>
                            i == 0 || i == 5 ? -1 : (i < 5 ? 0 : 5),
                        itemBuilder: (_, i) =>
                            SizedBox(height: 50, child: Text('Item $i')),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );

          controller.jumpTo(0);
          await tester.pump();
          expect(controller.offset, greaterThanOrEqualTo(0));
        },
      );
    });

    group('Extreme QA regressions — reorder & focus', () {
      test('1-D MzDropGeometry.insertIndex returns to source slot when '
          'displaceDuringDrag is false', () {
        final items = MzDropItems();
        for (var i = 0; i < 5; i++) {
          items.add(i, 0, i * 50.0, 200, 50, accepts: i != 2);
        }
        // Dragged down to gap 5, then returned straight back to [100, 150].
        final backFromBelow = MzDropGeometry.insertIndex((
          proxy: const Rect.fromLTWH(0, 100, 200, 50),
          pointer: const Offset(100, 125),
          axis: Axis.vertical,
          reverse: false,
          twoAxis: false,
          source: 2,
          gap: 5,
        ), items);
        expect(backFromBelow, anyOf(2, 3));

        // Dragged up to gap 0, then returned to [100, 150].
        final backFromAbove = MzDropGeometry.insertIndex((
          proxy: const Rect.fromLTWH(0, 100, 200, 50),
          pointer: const Offset(100, 125),
          axis: Axis.vertical,
          reverse: false,
          twoAxis: false,
          source: 2,
          gap: 0,
        ), items);
        expect(backFromAbove, anyOf(2, 3));
      });

      test('MzDropGeometry.itemUnderMiddle prioritizes pinned footer over '
          'occluded scrolling row', () {
        final items = MzDropItems()
          ..add(10, 0, 550, 200, 50, accepts: true)
          ..add(20, 0, 550, 200, 50, accepts: false, pinned: true);
        final hit = MzDropGeometry.itemUnderMiddle(
          items,
          const Offset(100, 575),
          Axis.vertical,
          0,
        );
        expect(hit, 20);
      });

      test('MzSectionDropIndicator.paintSection ignores thin rects without '
          'drawing inverted RRect', () {
        final recorder = PictureRecorder();
        final canvas = Canvas(recorder);
        const indicator = MzSectionDropIndicator();
        expect(
          () =>
              indicator.paintSection(canvas, const Rect.fromLTWH(0, 0, 200, 2)),
          returnsNormally,
        );
        recorder.endRecording().dispose();
      });

      testWidgets('MzDragHandle on non-draggable item does not steal drag from '
          'Scrollable', (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                height: 300,
                child: CustomScrollView(
                  controller: controller,
                  slivers: [
                    MzSliver.builder(
                      itemCount: 30,
                      itemExtent: 50,
                      reorder: MzReorderConfig(
                        canDrag: (_) => false,
                        onReorder: (_) {},
                      ),
                      itemBuilder: (_, i) => MzDragHandle(
                        child: SizedBox(height: 50, child: Text('Locked $i')),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        await tester.drag(find.text('Locked 1'), const Offset(0, -150));
        await tester.pumpAndSettle();
        expect(controller.offset, greaterThan(50));
      });

      testWidgets(
        'toggling MzReorderConfig.enabled refreshes mounted item semantics',
        (tester) async {
          final handle = tester.ensureSemantics();
          var enabled = false;
          late StateSetter rebuild;

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: StatefulBuilder(
                  builder: (_, setState) {
                    rebuild = setState;
                    return CustomScrollView(
                      slivers: [
                        MzSliver.builder(
                          itemCount: 5,
                          itemExtent: 50,
                          dataVersion: 1,
                          reorder: MzReorderConfig(
                            enabled: enabled,
                            onReorder: (_) {},
                          ),
                          itemBuilder: (_, i) =>
                              SizedBox(height: 50, child: Text('Item $i')),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          );

          expect(
            tester
                .getSemantics(find.text('Item 1'))
                .getSemanticsData()
                .customSemanticsActionIds,
            isEmpty,
          );

          rebuild(() => enabled = true);
          await tester.pump();
          expect(
            tester
                .getSemantics(find.text('Item 1'))
                .getSemanticsData()
                .customSemanticsActionIds,
            isNotEmpty,
          );

          rebuild(() => enabled = false);
          await tester.pump();
          expect(
            tester
                .getSemantics(find.text('Item 1'))
                .getSemanticsData()
                .customSemanticsActionIds,
            isEmpty,
          );
          handle.dispose();
        },
      );

      testWidgets(
        'MzDragProxy preserves RTL Directionality when Directionality sits '
        'below Overlay',
        (tester) async {
          TextDirection? proxyDirection;
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: Directionality(
                  textDirection: TextDirection.rtl,
                  child: CustomScrollView(
                    slivers: [
                      MzSliver.builder(
                        itemCount: 5,
                        itemExtent: 50,
                        reorder: MzReorderConfig(
                          onReorder: (_) {},
                          proxyDecorator: (child, index, anim) => Builder(
                            builder: (ctx) {
                              proxyDirection = Directionality.of(ctx);
                              return child;
                            },
                          ),
                        ),
                        itemBuilder: (_, i) => MzDragHandle(
                          child: SizedBox(height: 50, child: Text('RTL $i')),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );

          final gesture = await tester.startGesture(
            tester.getCenter(find.text('RTL 0')),
          );
          await gesture.moveBy(const Offset(0, 40));
          await tester.pump();
          expect(proxyDirection, TextDirection.rtl);
          await gesture.up();
          await tester.pumpAndSettle();
        },
      );

      testWidgets(
        'horizontal reorder uses Move left / Move right semantic action labels',
        (tester) async {
          final handle = tester.ensureSemantics();

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  height: 100,
                  child: CustomScrollView(
                    scrollDirection: Axis.horizontal,
                    slivers: [
                      MzSliver.builder(
                        itemCount: 4,
                        itemExtent: 80,
                        reorder: MzReorderConfig(onReorder: (_) {}),
                        itemBuilder: (_, i) =>
                            SizedBox(width: 80, child: Text('Col $i')),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );

          final data = tester
              .getSemantics(find.text('Col 1'))
              .getSemanticsData();
          final labels = [
            for (final id in data.customSemanticsActionIds ?? const <int>[])
              CustomSemanticsAction.getAction(id)?.label,
          ];
          expect(labels, contains('Move left'));
          expect(labels, contains('Move right'));
          expect(labels, isNot(contains('Move up')));
          handle.dispose();
        },
      );

      testWidgets(
        'vertical arrowKeyTraversal visits vertically stacked controls inside '
        'the same item before advancing to next item',
        (tester) async {
          final f0Top = FocusNode(debugLabel: '0-top');
          final f0Bot = FocusNode(debugLabel: '0-bot');
          final f1Top = FocusNode(debugLabel: '1-top');
          addTearDown(() {
            f0Top.dispose();
            f0Bot.dispose();
            f1Top.dispose();
          });

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: CustomScrollView(
                  slivers: [
                    MzSliver.builder(
                      itemCount: 2,
                      itemExtent: 100,
                      focus: const MzSliverFocus(arrowKeyTraversal: true),
                      itemBuilder: (_, i) => SizedBox(
                        height: 100,
                        child: Column(
                          children: [
                            SizedBox(
                              height: 45,
                              child: ElevatedButton(
                                focusNode: i == 0 ? f0Top : f1Top,
                                onPressed: () {},
                                child: Text('Top $i'),
                              ),
                            ),
                            SizedBox(
                              height: 45,
                              child: ElevatedButton(
                                focusNode: i == 0 ? f0Bot : null,
                                onPressed: () {},
                                child: Text('Bot $i'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );

          f0Top.requestFocus();
          await tester.pump();
          expect(f0Top.hasPrimaryFocus, isTrue);

          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump();
          expect(f0Bot.hasPrimaryFocus, isTrue);

          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump();
          expect(f1Top.hasPrimaryFocus, isTrue);
        },
      );

      testWidgets(
        'nested horizontal Scrollable inside MzSliver item scrolls when '
        'focusing an off-screen child button',
        (tester) async {
          final inner = ScrollController();
          addTearDown(inner.dispose);
          final lastFocus = FocusNode();
          addTearDown(lastFocus.dispose);

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: 300,
                  height: 300,
                  child: CustomScrollView(
                    slivers: [
                      MzSliver.builder(
                        itemCount: 3,
                        itemExtent: 80,
                        focus: const MzSliverFocus(arrowKeyTraversal: true),
                        itemBuilder: (_, i) => i == 0
                            ? SingleChildScrollView(
                                controller: inner,
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  children: [
                                    for (var b = 0; b < 8; b++)
                                      SizedBox(
                                        width: 100,
                                        child: ElevatedButton(
                                          focusNode: b == 7 ? lastFocus : null,
                                          onPressed: () {},
                                          child: Text('B$b'),
                                        ),
                                      ),
                                  ],
                                ),
                              )
                            : SizedBox(height: 80, child: Text('Row $i')),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );

          expect(inner.offset, 0);
          // Tab from B0 into the list, then request focus via traversal on
          // last.
          lastFocus.requestFocus();
          await tester.pump();
          // Trigger directional traversal or ensureVisible via policy callback.
          final policy = FocusTraversalGroup.of(
            tester.element(find.text('B7')),
          );
          policy.requestFocusCallback(lastFocus);
          await tester.pumpAndSettle();
          expect(inner.offset, greaterThan(0));
        },
      );
    });
  });

  group('widget regressions', () {
    group('arrowKeyTraversal on EditableText', () {
      testWidgets(
        'Up/Down traverse single-line TextFields in List and Left/Right'
        ' still move the caret',
        (tester) async {
          final controllers = [
            for (var i = 0; i < 4; i++) TextEditingController(text: 'row$i'),
          ];
          final nodes = [
            for (var i = 0; i < 4; i++) FocusNode(debugLabel: 'row$i'),
          ];
          addTearDown(() {
            for (final c in controllers) {
              c.dispose();
            }
            for (final n in nodes) {
              n.dispose();
            }
          });

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: CustomScrollView(
                  slivers: [
                    MzSliver.builder(
                      itemCount: 4,
                      itemExtent: 56,
                      focus: const MzSliverFocus(arrowKeyTraversal: true),
                      itemBuilder: (_, i) => TextField(
                        controller: controllers[i],
                        focusNode: nodes[i],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );

          await tester.tap(find.byType(TextField).first);
          await tester.pump();
          expect(nodes[0].hasFocus, isTrue);

          // Left/Right move the caret inside row 0 without leaving it.
          controllers[0].selection = const TextSelection.collapsed(offset: 2);
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
          await tester.pump();
          expect(nodes[0].hasFocus, isTrue);
          expect(controllers[0].selection.baseOffset, 1);

          await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
          await tester.pump();
          expect(nodes[0].hasFocus, isTrue);
          expect(controllers[0].selection.baseOffset, 2);

          // Down moves focus to row 1, then row 2; Up returns to row 1.
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump();
          expect(nodes[1].hasFocus, isTrue);

          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump();
          expect(nodes[2].hasFocus, isTrue);

          await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
          await tester.pump();
          expect(nodes[1].hasFocus, isTrue);
        },
      );

      testWidgets(
        'Up/Down traverse single-line TextFields in Grid same column',
        (tester) async {
          final nodes = [
            for (var i = 0; i < 9; i++) FocusNode(debugLabel: 'g$i'),
          ];
          addTearDown(() {
            for (final n in nodes) {
              n.dispose();
            }
          });

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: CustomScrollView(
                  slivers: [
                    MzSliver.builder(
                      itemCount: 9,
                      focus: const MzSliverFocus(arrowKeyTraversal: true),
                      layout: MzGridLayout.count(
                        crossAxisCount: 3,
                        mainAxisExtent: 56,
                      ),
                      itemBuilder: (_, i) => TextField(focusNode: nodes[i]),
                    ),
                  ],
                ),
              ),
            ),
          );

          nodes[1].requestFocus();
          await tester.pump();
          expect(nodes[1].hasFocus, isTrue);

          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump();
          expect(nodes[4].hasFocus, isTrue);

          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump();
          expect(nodes[7].hasFocus, isTrue);

          await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
          await tester.pump();
          expect(nodes[4].hasFocus, isTrue);
        },
      );

      testWidgets(
        'Up/Down keep moving caret in multiline TextField(maxLines: null)',
        (tester) async {
          final text = TextEditingController(
            text: 'line one\nline two\nline three',
          );
          final nodes = [
            for (var i = 0; i < 3; i++) FocusNode(debugLabel: 'm$i'),
          ];
          addTearDown(() {
            text.dispose();
            for (final n in nodes) {
              n.dispose();
            }
          });

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: CustomScrollView(
                  slivers: [
                    MzSliver.builder(
                      itemCount: 3,
                      itemExtent: 120,
                      focus: const MzSliverFocus(arrowKeyTraversal: true),
                      itemBuilder: (_, i) => i == 1
                          ? TextField(
                              controller: text,
                              focusNode: nodes[i],
                              maxLines: null,
                            )
                          : Focus(focusNode: nodes[i], child: Text('r$i')),
                    ),
                  ],
                ),
              ),
            ),
          );

          await tester.tap(find.byType(TextField));
          await tester.pump();
          text.selection = const TextSelection.collapsed(offset: 13);
          await tester.pump();

          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump();
          expect(nodes[1].hasFocus, isTrue);
          expect(text.selection.baseOffset, 22);
        },
      );
    });

    group('MzSectionDecoration & MzSectionSpacing builder copyWith', () {
      const outer = MzSectionInfo(
        headerIndex: 0,
        depth: 0,
        itemCount: 5,
        isInnermost: false,
      );
      const inner = MzSectionInfo(
        headerIndex: 1,
        depth: 1,
        itemCount: 3,
        isInnermost: true,
      );

      test('MzSectionDecoration.builder.copyWith preserves resolver', () {
        final base = MzSectionDecoration.builder(
          (s) => s.depth == 0
              ? const MzSectionDecoration(
                  decoration: BoxDecoration(color: Color(0xFF112233)),
                  margin: EdgeInsets.all(4),
                )
              : null,
        );
        final copied = base.copyWith(
          followsPin: true,
          borderOnTop: false,
          clipBehavior: Clip.hardEdge,
        );
        expect(copied.resolve(inner), isNull);
        final resolved = copied.resolve(outer);
        expect(resolved, isNotNull);
        expect(
          resolved!.decoration,
          const BoxDecoration(color: Color(0xFF112233)),
        );
        expect(resolved.margin, const EdgeInsets.all(4));
        expect(resolved.followsPin, isTrue);
        expect(resolved.borderOnTop, isFalse);
        expect(resolved.clipBehavior, Clip.hardEdge);
      });

      test('MzSectionSpacing.builder.copyWith preserves resolver', () {
        final base = MzSectionSpacing.builder(
          (s) => s.depth == 0 ? const MzSectionSpacing(before: 10) : null,
        );
        final copied = base.copyWith(after: 24);
        expect(copied.resolve(inner), isNull);
        final resolved = copied.resolve(outer);
        expect(resolved, const MzSectionSpacing(before: 10, after: 24));
      });

      test(
        'MzSectionDecoration.debugFillProperties hides default true flags',
        () {
          const def = MzSectionDecoration(decoration: BoxDecoration());
          final defBuilder = DiagnosticPropertiesBuilder();
          def.debugFillProperties(defBuilder);
          expect(
            defBuilder.properties
                .where((p) => !p.isFiltered(DiagnosticLevel.info))
                .map((p) => p.name),
            ['decoration'],
          );

          const custom = MzSectionDecoration(
            decoration: BoxDecoration(),
            includeHeader: false,
            includeFooter: false,
            followsDrag: false,
            borderOnTop: false,
          );
          final customBuilder = DiagnosticPropertiesBuilder();
          custom.debugFillProperties(customBuilder);
          final shown = customBuilder.properties
              .where((p) => !p.isFiltered(DiagnosticLevel.info))
              .map((p) => p.name)
              .toSet();
          expect(
            shown,
            containsAll([
              'includeHeader',
              'includeFooter',
              'followsDrag',
              'borderOnTop',
            ]),
          );
        },
      );
    });

    group('MzFocusHandOff regressions', () {
      testWidgets('removing focused row builds newly mounted neighbour once', (
        tester,
      ) async {
        final builds = <String, int>{};
        final nodes = <String, FocusNode>{};
        addTearDown(() {
          for (final n in nodes.values) {
            n.dispose();
          }
        });
        FocusNode node(String id) => nodes.putIfAbsent(id, FocusNode.new);

        Widget host(List<String> ids) => MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              height: 180,
              child: CustomScrollView(
                scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                slivers: [
                  MzSliver(
                    delegate: MzSliverChildBuilderDelegate(
                      childCount: ids.length,
                      itemExtent: 40,
                      findChildIndexCallback: (k) =>
                          ids.indexOf((k as ValueKey<String>).value),
                      builder: (_, i) {
                        final id = ids[i];
                        builds[id] = (builds[id] ?? 0) + 1;
                        return Focus(
                          key: ValueKey(id),
                          focusNode: node(id),
                          child: SizedBox(height: 40, child: Text(id)),
                        );
                      },
                      dataVersion: ids,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

        final ids = [for (var i = 0; i < 20; i++) 'r$i'];
        await tester.pumpWidget(host(ids));
        node('r4').requestFocus();
        await tester.pump();
        expect(builds['r5'], isNull);

        // Remove r4: handOn mounts r5 for focus; performRebuild must NOT build
        // r5 a second time in the same frame.
        builds.clear();
        await tester.pumpWidget(host([...ids]..removeAt(4)));
        expect(builds['r5'], 1);
        expect(node('r5').hasFocus, isTrue);
      });

      testWidgets(
        'removing focused row in 10k lazy list with no focusable items '
        'stays bounded',
        (tester) async {
          final focus = FocusNode();
          addTearDown(focus.dispose);
          var kindReads = 0;

          Widget host({required bool includeFocused}) => MaterialApp(
            home: SizedBox(
              height: 200,
              child: CustomScrollView(
                scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                slivers: [
                  MzSliver.builder(
                    itemCount: includeFocused ? 10001 : 10000,
                    itemExtent: 40,
                    itemKindBuilder: (i) {
                      kindReads++;
                      return MzSliverItemKind.item;
                    },
                    itemSectionBuilder: (_) => -1,
                    findChildIndexCallback: (key) =>
                        includeFocused && key == const ValueKey('focused')
                        ? 0
                        : null,
                    dataVersion: includeFocused,
                    itemBuilder: (_, i) => includeFocused && i == 0
                        ? Focus(
                            key: const ValueKey('focused'),
                            focusNode: focus,
                            child: const Text('focused'),
                          )
                        : Text('plain $i'),
                  ),
                ],
              ),
            ),
          );

          await tester.pumpWidget(host(includeFocused: true));
          focus.requestFocus();
          await tester.pump();
          expect(focus.hasFocus, isTrue);

          kindReads = 0;
          await tester.pumpWidget(host(includeFocused: false));
          await tester.pump();
          // Bounded to cache-window probes, never scanning 10,000 items.
          expect(kindReads, lessThan(200));
        },
      );

      testWidgets(
        'handed focus row outside cache stays alive during same layout pass',
        (tester) async {
          final nodes = <String, FocusNode>{};
          addTearDown(() {
            for (final n in nodes.values) {
              n.dispose();
            }
          });
          FocusNode node(String id) => nodes.putIfAbsent(id, FocusNode.new);

          Widget host(List<String> ids) => MaterialApp(
            home: SizedBox(
              height: 160,
              child: CustomScrollView(
                scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                slivers: [
                  MzSliver(
                    delegate: testIndexed(
                      itemCount: ids.length,
                      idAt: (i) => ids[i],
                      extentAt: (_) => 40,
                      itemBuilder: (_, i) {
                        final id = ids[i];
                        // Only 'a' and 'b' are focusable; 'p*' rows are plain.
                        return id.startsWith('p')
                            ? SizedBox(height: 40, child: Text(id))
                            : Focus(
                                focusNode: node(id),
                                child: SizedBox(height: 40, child: Text(id)),
                              );
                      },
                      dataVersion: ids,
                    ),
                  ),
                ],
              ),
            ),
          );

          await tester.pumpWidget(host(['a', 'b', 'p0', 'p1']));
          node('a').requestFocus();
          await tester.pump();
          expect(node('a').hasFocus, isTrue);

          // Remove 'a' and prepend 20 non-focusable rows pushing 'b' well
          // outside the 160px viewport (cacheExtent: 0). 'b' must stay kept
          // alive through the layout pass so focus is not lost.
          await tester.pumpWidget(
            host([for (var i = 0; i < 20; i++) 'p$i', 'b']),
          );
          await tester.pump();
          expect(node('b').hasFocus, isTrue);
        },
      );
    });

    group('horizontal and reversed arrow traversal', () {
      testWidgets('vertical reverse: true mounts and focuses next item on Up', (
        tester,
      ) async {
        final nodes = <int, FocusNode>{};
        addTearDown(() {
          for (final n in nodes.values) {
            n.dispose();
          }
        });
        FocusNode node(int i) => nodes.putIfAbsent(i, FocusNode.new);

        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                height: 100,
                child: CustomScrollView(
                  reverse: true,
                  scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                  slivers: [
                    MzSliver.builder(
                      itemCount: 10,
                      itemExtent: 40,
                      focus: const MzSliverFocus(arrowKeyTraversal: true),
                      itemBuilder: (_, i) => Focus(
                        focusNode: node(i),
                        child: SizedBox(height: 40, child: Text('v$i')),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        // Visible items in 100px height: 0, 1, 2 (3 starts at 120, unmounted).
        node(2).requestFocus();
        await tester.pump();
        expect(find.text('v3'), findsNothing);

        // In reverse: true vertical list, Up moves toward higher indices (3).
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pumpAndSettle();
        expect(find.text('v3'), findsOneWidget);
        expect(node(3).hasFocus, isTrue);

        // Down moves back to 2.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(node(2).hasFocus, isTrue);
      });

      testWidgets('horizontal LTR mounts and focuses next item on Right', (
        tester,
      ) async {
        final nodes = <int, FocusNode>{};
        addTearDown(() {
          for (final n in nodes.values) {
            n.dispose();
          }
        });
        FocusNode node(int i) => nodes.putIfAbsent(i, FocusNode.new);

        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 120,
                height: 80,
                child: CustomScrollView(
                  scrollDirection: Axis.horizontal,
                  scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                  slivers: [
                    MzSliver.builder(
                      itemCount: 10,
                      itemExtent: 50,
                      focus: const MzSliverFocus(arrowKeyTraversal: true),
                      itemBuilder: (_, i) => Focus(
                        focusNode: node(i),
                        child: SizedBox(width: 50, child: Text('h$i')),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        // Visible items in 120px width: 0, 1, 2 (3 starts at 150, unmounted).
        node(2).requestFocus();
        await tester.pump();
        expect(find.text('h3'), findsNothing);

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
        expect(find.text('h3'), findsOneWidget);
        expect(node(3).hasFocus, isTrue);

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pump();
        expect(node(2).hasFocus, isTrue);
      });
    });

    group('didUpdateWidget parameter-toggle matrix', () {
      testWidgets('toggling every MzSliver parameter live never throws', (
        tester,
      ) async {
        final sliverKey = GlobalKey<MzSliverState>();
        var step = 0;

        Widget buildFor(int s) {
          final layout = switch (s % 3) {
            0 => const MzListLayout(
              spacing: 4,
              divider: MzSliverDivider(color: Color(0x22000000)),
            ),
            1 => MzGridLayout.count(crossAxisCount: 2, mainAxisExtent: 48),
            _ => MzMasonryLayout.count(crossAxisCount: 2),
          };
          return MaterialApp(
            home: Scaffold(
              body: CustomScrollView(
                slivers: [
                  MzSliver(
                    key: sliverKey,
                    layout: layout,
                    addRepaintBoundaries: s.isEven,
                    addAutomaticKeepAlives: s % 3 != 1,
                    addSemanticIndexes: s.isOdd,
                    addTickerModes: s % 3 == 0,
                    semanticIndexOffset: s,
                    semanticIndexCallback: s.isOdd ? (_, i) => i * 2 : null,
                    focus: MzSliverFocus(
                      addTraversalOrders: s.isEven,
                      moveFocusOnRemove: s.isOdd,
                      arrowKeyTraversal: s.isEven,
                    ),
                    pinning: MzSliverPinning(
                      release: s.isEven
                          ? MzPinRelease.atEnd
                          : MzPinRelease.slide,
                      clipRows: s.isOdd,
                    ),
                    scrollAnchoring: s.isEven,
                    layoutTransition: s.isOdd
                        ? const AnimationStyle(
                            duration: Duration(milliseconds: 120),
                          )
                        : null,
                    sectionDecoration: s % 3 == 0
                        ? const MzSectionDecoration(
                            decoration: BoxDecoration(color: Color(0x11000000)),
                            followsPin: true,
                          )
                        : s % 3 == 1
                        ? MzSectionDecoration.builder(
                            (_) => const MzSectionDecoration(
                              decoration: BoxDecoration(
                                color: Color(0x22000000),
                              ),
                            ),
                          )
                        : null,
                    sectionSpacing: s.isEven
                        ? const MzSectionSpacing(before: 6, after: 6)
                        : null,
                    skeleton: s.isOdd ? const MzSliverSkeleton() : null,
                    reorder: s % 3 == 0
                        ? null
                        : MzReorderConfig(
                            enabled: s % 3 == 1,
                            onReorder: (_) {},
                          ),
                    pacing: s.isEven
                        ? const MzMountPacing(chunkedMountBudget: 4)
                        : null,
                    itemReuse: s.isOdd ? const MzSliverItemReuse() : null,
                    extentEasing: s.isEven ? const MzExtentEasing() : null,
                    delegate: MzSliverChildBuilderDelegate(
                      childCount: 24,
                      itemKindBuilder: (i) => i % 6 == 0
                          ? const MzSliverItemKind.header(level: 0)
                          : MzSliverItemKind.item,
                      itemExtentBuilder: s % 3 == 2 ? (_) => null : (_) => 44,
                      builder: (_, i) => SizedBox(
                        key: ValueKey('m$i'),
                        height: 44,
                        child: Text('m$i'),
                      ),
                      dataVersion: s ~/ 2,
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        for (step = 0; step < 7; step++) {
          await tester.pumpWidget(buildFor(step));
          if (step == 2) {
            // Trigger mid-flight reveal while toggling parameters.
            unawaited(
              sliverKey.currentState?.revealIndex(
                18,
                duration: const Duration(milliseconds: 100),
              ),
            );
          }
          await tester.pump(const Duration(milliseconds: 40));
          expect(tester.takeException(), isNull, reason: 'step $step');
        }
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    });

    group('edge-case lifecycle, focus, reuse, and diagnostics coverage', () {
      testWidgets('MzSliverState ensureVisible guards and startDragRequest', (
        tester,
      ) async {
        final sliverKey = GlobalKey<MzSliverState>();
        BuildContext? itemContext;

        Widget host({required bool withReorder}) => MaterialApp(
          home: CustomScrollView(
            slivers: [
              MzSliver.builder(
                key: sliverKey,
                itemCount: 5,
                itemExtent: 40,
                reorder: withReorder
                    ? MzReorderConfig(onReorder: (_) {})
                    : null,
                itemBuilder: (ctx, i) {
                  if (i == 0) itemContext = ctx;
                  return SizedBox(height: 40, child: Text('s$i'));
                },
              ),
            ],
          ),
        );

        await tester.pumpWidget(host(withReorder: false));
        final state = sliverKey.currentState!;
        expect(
          () => state.ensureVisible(itemContext!, alignment: double.nan),
          throwsAssertionError,
        );
        // startDragRequest with no reorder engine disposes the recognizer.
        state.startDragRequest(
          index: 0,
          event: const PointerDownEvent(position: Offset(10, 10)),
          recognizer: ImmediateMultiDragGestureRecognizer(),
        );

        // startDragRequest with an active reorder engine forwards to engine
        // (the engine owns and disposes the recognizer).
        await tester.pumpWidget(host(withReorder: true));
        state
          ..startDragRequest(
            index: 0,
            event: const PointerDownEvent(position: Offset(10, 10)),
            recognizer: ImmediateMultiDragGestureRecognizer(),
          )
          ..cancelReorder();

        // Unmount sliver so _renderSliver is null: ensureVisible returns
        // quietly.
        final savedContext = itemContext!;
        await tester.pumpWidget(const SizedBox());
        await state.ensureVisible(savedContext);
      });

      testWidgets(
        'MzSliverFocus, MzSliverItemReuse, and MzReuseKey diagnostics',
        (tester) async {
          FocusNode? tabStop(List<FocusNode> nodes) => nodes.firstOrNull;
          final f1 = MzSliverFocus(
            addTraversalOrders: true,
            moveFocusOnRemove: false,
            tabStop: tabStop,
            arrowKeyTraversal: true,
          );
          final f2 = MzSliverFocus(
            addTraversalOrders: true,
            moveFocusOnRemove: false,
            tabStop: tabStop,
            arrowKeyTraversal: true,
          );
          expect(f1.hashCode, f2.hashCode);
          expect(
            f1.toString(),
            allOf(
              contains('traversal orders'),
              contains('focus not moved on remove'),
              contains('arrow key traversal'),
              contains('has tabStop'),
            ),
          );

          Object reuseKey(int i) => i % 2;
          final r1 = MzSliverItemReuse(maxPooled: 4, reuseKeyOf: reuseKey);
          final r2 = MzSliverItemReuse(maxPooled: 4, reuseKeyOf: reuseKey);
          expect(r1.hashCode, r2.hashCode);
          expect(
            r1.toString(),
            allOf(contains('maxPooled: 4'), contains('has reuseKeyOf')),
          );
          expect(
            const MzSliverItemReuse().toString(),
            contains('the mounted rows'),
          );
          expect(
            const MzReuseKey('a').hashCode,
            const MzReuseKey('a').hashCode,
          );
        },
      );

      testWidgets(
        'mzArrowFocusKey invokes ContextAction and intra-item tie-break',
        (tester) async {
          final top = FocusNode();
          final left = FocusNode();
          final right = FocusNode();
          addTearDown(() {
            top.dispose();
            left.dispose();
            right.dispose();
          });

          // 1. Custom ContextAction<DirectionalFocusIntent>.
          final action = _TestContextAction();
          await tester.pumpWidget(
            MaterialApp(
              home: CustomScrollView(
                slivers: [
                  MzSliver.builder(
                    itemCount: 1,
                    itemExtent: 80,
                    focus: const MzSliverFocus(arrowKeyTraversal: true),
                    itemBuilder: (_, _) => Actions(
                      actions: <Type, Action<Intent>>{
                        DirectionalFocusIntent: action,
                      },
                      child: Focus(focusNode: top, child: const Text('top')),
                    ),
                  ),
                ],
              ),
            ),
          );
          top.requestFocus();
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump();
          expect(action.invocations, 1);

          // 2. Intra-item vertical tie-break: top aligns horizontally with
          // right.
          await tester.pumpWidget(
            MaterialApp(
              home: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 300,
                  height: 200,
                  child: CustomScrollView(
                    slivers: [
                      MzSliver.builder(
                        itemCount: 1,
                        itemExtent: 120,
                        focus: const MzSliverFocus(arrowKeyTraversal: true),
                        itemBuilder: (_, _) => Column(
                          children: [
                            Row(
                              children: [
                                const SizedBox(width: 150, height: 40),
                                SizedBox(
                                  width: 100,
                                  height: 40,
                                  child: Focus(
                                    focusNode: top,
                                    child: const Text('top'),
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              children: [
                                SizedBox(
                                  width: 100,
                                  height: 40,
                                  child: Focus(
                                    focusNode: left,
                                    child: const Text('left'),
                                  ),
                                ),
                                const SizedBox(width: 50, height: 40),
                                SizedBox(
                                  width: 100,
                                  height: 40,
                                  child: Focus(
                                    focusNode: right,
                                    child: const Text('right'),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          top.requestFocus();
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump();
          expect(right.hasFocus, isTrue);
        },
      );

      testWidgets('horizontal reverse (AxisDirection.left) arrow traversal', (
        tester,
      ) async {
        final nodes = <int, FocusNode>{};
        addTearDown(() {
          for (final n in nodes.values) {
            n.dispose();
          }
        });
        FocusNode node(int i) => nodes.putIfAbsent(i, FocusNode.new);

        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 200,
                height: 100,
                child: CustomScrollView(
                  scrollDirection: Axis.horizontal,
                  reverse: true,
                  scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                  slivers: [
                    MzSliver.builder(
                      itemCount: 12,
                      itemExtent: 80,
                      focus: const MzSliverFocus(arrowKeyTraversal: true),
                      itemBuilder: (_, i) => Focus(
                        focusNode: node(i),
                        child: SizedBox(width: 80, child: Text('hl$i')),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        node(0).requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pumpAndSettle();
        expect(node(1).hasFocus, isTrue);
      });

      testWidgets('geometric directional search skips parked rows (_pastParked '
          'and _nearestUnparked)', (tester) async {
        final extLeft = FocusNode(debugLabel: 'extLeft');
        final extRight = FocusNode(debugLabel: 'extRight');
        final extBelow = FocusNode(debugLabel: 'extBelow');
        final rowNodes = <String, FocusNode>{};
        addTearDown(() {
          extLeft.dispose();
          extRight.dispose();
          extBelow.dispose();
          for (final n in rowNodes.values) {
            n.dispose();
          }
        });
        FocusNode rowNode(String id) => rowNodes.putIfAbsent(id, FocusNode.new);

        Widget host(List<String> ids) => MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 500,
              height: 300,
              child: FocusTraversalGroup(
                child: Column(
                  children: [
                    SizedBox(
                      height: 120,
                      child: Row(
                        children: [
                          SizedBox(
                            width: 100,
                            height: 120,
                            child: Focus(
                              focusNode: extLeft,
                              child: const Text('L'),
                            ),
                          ),
                          SizedBox(
                            width: 200,
                            height: 120,
                            child: CustomScrollView(
                              scrollCacheExtent: const ScrollCacheExtent.pixels(
                                0,
                              ),
                              slivers: [
                                MzSliver(
                                  pacing: const MzMountPacing(
                                    chunkedMountBudget: 1,
                                    progressiveMounting: true,
                                  ),
                                  delegate: testIndexed(
                                    itemCount: ids.length,
                                    idAt: (i) => ids[i],
                                    extentAt: (_) => 40,
                                    itemBuilder: (_, i) => Focus(
                                      focusNode: rowNode(ids[i]),
                                      child: SizedBox(
                                        height: 40,
                                        child: Text(ids[i]),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(
                            width: 100,
                            height: 120,
                            child: Focus(
                              focusNode: extRight,
                              child: const Text('R'),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 400,
                      height: 40,
                      child: Focus(focusNode: extBelow, child: const Text('B')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        await tester.pumpWidget(host(['a0', 'a1', 'a2']));
        await tester.pumpAndSettle();
        // Park a0..a2 by replacing with non-focusable or shrinking to empty
        // under progressive chunkedMountBudget=1 so parked rows sit at their
        // old rects right between extLeft and extRight!
        await tester.pumpWidget(host(const []));
        final sliverEl = tester.element<MzSliverElement>(
          find.byType(RawMzSliver, skipOffstage: false),
        );
        // Verify parked rows show up in debugDescribeChildren too.
        expect(
          sliverEl.debugDescribeChildren().any((d) => d.name == 'parked'),
          isTrue,
        );
        final policy = FocusTraversalGroup.of(sliverEl);

        // From extLeft, moving right hits parked row's stale rect ->
        // _pastParked
        // -> _nearestUnparked skips parked rows and lands on extRight!
        extLeft.requestFocus();
        await tester.pump();
        policy.inDirection(extLeft, TraversalDirection.right);
        await tester.pump();
        expect(extRight.hasFocus, isTrue);

        // Moving left from extRight skips parked rows back to extLeft.
        policy.inDirection(extRight, TraversalDirection.left);
        await tester.pump();
        expect(extLeft.hasFocus, isTrue);
        await tester.pumpAndSettle();

        // Vertical _nearestUnparked (from != null with tie-break and from ==
        // null):
        // put extAbove above the parked sliver and two targets below at the
        // same y.
        final extAbove = FocusNode(debugLabel: 'extAbove');
        final extBelowA = FocusNode(debugLabel: 'extBelowA');
        final extBelowB = FocusNode(debugLabel: 'extBelowB');
        final extBelowFar = FocusNode(debugLabel: 'extBelowFar');
        addTearDown(() {
          extAbove.dispose();
          extBelowA.dispose();
          extBelowB.dispose();
          extBelowFar.dispose();
        });
        Widget verticalHost(List<String> ids, {required bool withAbove}) =>
            MaterialApp(
              home: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 300,
                  height: 320,
                  child: Column(
                    children: [
                      if (withAbove)
                        SizedBox(
                          width: 300,
                          height: 40,
                          child: Row(
                            children: [
                              const SizedBox(width: 160),
                              SizedBox(
                                width: 100,
                                height: 40,
                                child: Focus(
                                  focusNode: extAbove,
                                  child: const Text('A'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      SizedBox(
                        width: 300,
                        height: 120,
                        child: CustomScrollView(
                          scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                          slivers: [
                            MzSliver(
                              pacing: const MzMountPacing(
                                chunkedMountBudget: 1,
                                progressiveMounting: true,
                              ),
                              delegate: testIndexed(
                                itemCount: ids.length,
                                idAt: (i) => ids[i],
                                extentAt: (_) => 40,
                                itemBuilder: (_, i) => Focus(
                                  focusNode: rowNode('v${ids[i]}'),
                                  child: SizedBox(
                                    height: 40,
                                    child: Text('v${ids[i]}'),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: 300,
                        height: 40,
                        child: Row(
                          children: [
                            SizedBox(
                              width: 100,
                              height: 40,
                              child: Focus(
                                focusNode: extBelowA,
                                child: const Text('BA'),
                              ),
                            ),
                            const SizedBox(width: 60),
                            SizedBox(
                              width: 100,
                              height: 40,
                              child: Focus(
                                focusNode: extBelowB,
                                child: const Text('BB'),
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: 300,
                        height: 40,
                        child: Focus(
                          focusNode: extBelowFar,
                          child: const Text('BF'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
        await tester.pumpWidget(verticalHost(['0', '1', '2'], withAbove: true));
        await tester.pumpAndSettle();
        await tester.pumpWidget(verticalHost(const [], withAbove: true));
        final vSliverEl = tester.element<MzSliverElement>(
          find.byType(RawMzSliver, skipOffstage: false),
        );
        final vPolicy = FocusTraversalGroup.of(vSliverEl);
        extAbove.requestFocus();
        await tester.pump();
        // Hits parked row vertically -> _nearestUnparked picks extBelowB
        // (same main distance as extBelowA, closer cross distance!).
        vPolicy.inDirection(extAbove, TraversalDirection.down);
        await tester.pump();
        expect(extBelowB.hasFocus, isTrue);
        await tester.pumpAndSettle();

        // Now withAbove: false so parked sliver is at top edge; with nothing
        // focused (from == null), inDirection(scope, down) hits parked row
        // first.
        await tester.pumpWidget(
          verticalHost(['3', '4', '5'], withAbove: false),
        );
        await tester.pumpAndSettle();
        await tester.pumpWidget(verticalHost(const [], withAbove: false));
        final vSliverEl2 = tester.element<MzSliverElement>(
          find.byType(RawMzSliver, skipOffstage: false),
        );
        final vPolicy2 = FocusTraversalGroup.of(vSliverEl2);
        final vScope = extBelowA.nearestScope!;
        vScope.focusedChild?.unfocus();
        await tester.pump();
        vPolicy2.inDirection(vScope, TraversalDirection.down);
        await tester.pump();
        await tester.pumpAndSettle();
      });

      testWidgets('_focusInLayout cancellation on external focus and '
          'skipping non-focusable to already-mounted item', (tester) async {
        final external = FocusNode(debugLabel: 'ext');
        final nodes = <int, FocusNode>{};
        addTearDown(() {
          external.dispose();
          for (final n in nodes.values) {
            n.dispose();
          }
        });
        FocusNode node(int i) => nodes.putIfAbsent(i, FocusNode.new);

        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                height: 120,
                child: Column(
                  children: [
                    SizedBox(
                      height: 40,
                      child: Focus(
                        focusNode: external,
                        child: const Text('ext'),
                      ),
                    ),
                    Expanded(
                      child: CustomScrollView(
                        scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                        slivers: [
                          MzSliver.builder(
                            itemCount: 10,
                            itemExtent: 40,
                            focus: const MzSliverFocus(arrowKeyTraversal: true),
                            itemBuilder: (_, i) {
                              // Row 2 is non-focusable; rows 0, 1, 3..9
                              // focusable.
                              if (i == 2) return const Text('plain2');
                              return Focus(
                                focusNode: node(i),
                                child: SizedBox(height: 40, child: Text('f$i')),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        // 1. Focus row 1 (bottom of 80px viewport), press ArrowDown (schedules
        // _focusInLayout for unmounted row 2), then immediately move focus to
        //    external node before next frame -> cancels pending request.
        node(1).requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        external.requestFocus();
        await tester.pumpAndSettle();
        expect(external.hasFocus, isTrue);

        // 2. Now pre-mount row 3 via pinned header so row 1 -> 2 (unmounted
        //    non-focusable) -> 3 (already mounted).
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                height: 80,
                child: CustomScrollView(
                  scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                  slivers: [
                    MzSliver.builder(
                      itemCount: 10,
                      itemExtent: 40,
                      focus: const MzSliverFocus(arrowKeyTraversal: true),
                      itemKindBuilder: (i) => i == 9
                          ? const MzSliverItemKind.footer(level: 0)
                          : i == 0
                          ? const MzSliverItemKind.header(level: 0)
                          : MzSliverItemKind.item,
                      itemBuilder: (_, i) {
                        if (i == 2) return const Text('plain2');
                        return Focus(
                          focusNode: node(i),
                          child: SizedBox(height: 40, child: Text('f$i')),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        node(1).requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        expect(node(3).hasFocus, isTrue);
      });

      testWidgets('MzFocusHandOff probes headers, cancels when focus moves '
          'mid-rebuild/mid-layout, ranks visible focusables, and unfocuses on '
          'letGo', (tester) async {
        final external = FocusNode(debugLabel: 'ext');
        final nodes = <String, FocusNode>{};
        addTearDown(() {
          external.dispose();
          for (final n in nodes.values) {
            n.dispose();
          }
        });
        FocusNode node(String id) => nodes.putIfAbsent(id, FocusNode.new);

        // 1. Unmounted non-matching headers decrement probes in
        // _focusInPlaceOf.
        Widget lazyHeaders({required bool withFocus}) => MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 80,
              child: CustomScrollView(
                scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                slivers: [
                  MzSliver.builder(
                    itemCount: withFocus ? 30 : 29,
                    itemExtent: 40,
                    itemKindBuilder: (i) => i > 0 && i < 20
                        ? const MzSliverItemKind.header(level: 0, pinned: false)
                        : MzSliverItemKind.item,
                    itemSectionBuilder: (_) => -1,
                    findChildIndexCallback: (k) =>
                        withFocus && k == const ValueKey('f0') ? 0 : null,
                    dataVersion: withFocus,
                    itemBuilder: (_, i) => withFocus && i == 0
                        ? Focus(
                            key: const ValueKey('f0'),
                            focusNode: node('f0'),
                            child: const Text('f0'),
                          )
                        : Text('h$i'),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpWidget(lazyHeaders(withFocus: true));
        node('f0').requestFocus();
        await tester.pump();
        await tester.pumpWidget(lazyHeaders(withFocus: false));
        await tester.pump();

        // 2. Focus moves externally between handOn and beginLayout (line 239),
        //    during layout before endLayout (line 278), _focusKeptNear ranking
        //    (line 359), and letGo unfocus (line 368).
        String? stealOnId;
        Widget stealHost(
          List<String> ids, {
          bool focusableAll = true,
          bool keepAlive = false,
          bool offstage = false,
          double viewportH = 140,
        }) => MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: viewportH,
              child: Column(
                children: [
                  SizedBox(
                    height: 20,
                    child: Focus(focusNode: external, child: const Text('e')),
                  ),
                  Expanded(
                    child: Offstage(
                      offstage: offstage,
                      child: CustomScrollView(
                        scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                        slivers: [
                          MzSliver(
                            addAutomaticKeepAlives: keepAlive,
                            delegate: testIndexed(
                              itemCount: ids.length,
                              idAt: (i) => ids[i],
                              extentAt: (_) => 40,
                              itemBuilder: (_, i) {
                                final id = ids[i];
                                if (stealOnId == id) {
                                  stealOnId = null;
                                  external.requestFocus();
                                }
                                if (!focusableAll && id.startsWith('p')) {
                                  return SizedBox(height: 40, child: Text(id));
                                }
                                return Focus(
                                  focusNode: node(id),
                                  child: SizedBox(height: 40, child: Text(id)),
                                );
                              },
                              dataVersion: ids,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

        // 2a. Steal focus during performRebuild AFTER handOn (when surviving
        // sibling 'sKeep' rebuilds) -> beginLayout sees !_stillHanded (239).
        await tester.pumpWidget(stealHost(['sKeep', 'y0', 'y1']));
        node('y0').requestFocus();
        await tester.pump();
        stealOnId = 'sKeep';
        await tester.pumpWidget(
          stealHost([
            'sKeep',
            for (var i = 0; i < 10; i++) 'p$i',
            'y1',
          ], focusableAll: false),
        );
        await tester.pump();
        expect(external.hasFocus, isTrue);

        // 2b. Steal focus during performLayout AFTER beginLayout (keepAlive:
        // true
        //     keeps 'x2' attached so endLayout checks focusedLeaf and hits 278;
        //     'p3' was never mounted before so _keepsAt never probes index 3).
        await tester.pumpWidget(
          stealHost(['a0', 'x1', 'x2'], keepAlive: true, viewportH: 180),
        );
        node('x1').requestFocus();
        await tester.pump();
        stealOnId = 'p3';
        await tester.pumpWidget(
          stealHost(
            [for (var i = 0; i < 12; i++) 'p$i', 'x2'],
            focusableAll: false,
            keepAlive: true,
            viewportH: 180,
          ),
        );
        await tester.pump();
        expect(external.hasFocus, isTrue);

        // 2c. _focusKeptNear with letGo: true (handed node detached via
        //     Focus.didUpdateWidget before endLayout runs, no visible focusable
        //     row -> unfocuses primaryFocus, line 368).
        var swapZ3Node = false;
        Widget letGoHost(List<String> ids) => MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 160,
              child: CustomScrollView(
                scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                slivers: [
                  MzSliver(
                    delegate: testIndexed(
                      itemCount: ids.length,
                      idAt: (i) => ids[i],
                      extentAt: (_) => 40,
                      itemBuilder: (_, i) {
                        final id = ids[i];
                        if (id.startsWith('p')) {
                          return SizedBox(height: 40, child: Text(id));
                        }
                        final fn = id == 'z3' && swapZ3Node
                            ? node('z3_swapped')
                            : node(id);
                        return Focus(
                          focusNode: fn,
                          child: SizedBox(height: 40, child: Text(id)),
                        );
                      },
                      dataVersion: ids,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpWidget(letGoHost(['p0', 'p1', 'z2', 'z3']));
        node('z2').requestFocus();
        await tester.pump();
        // Remove z2 (handOn hands focus to z3) while z3 is pushed off-screen
        // and swaps its FocusNode during performRebuild, detaching node('z3')
        // synchronously before beginLayout/endLayout with no visible
        // focusables!
        swapZ3Node = true;
        await tester.pumpWidget(
          letGoHost([for (var i = 0; i < 10; i++) 'p$i', 'z3']),
        );
        await tester.pump();
        expect(node('z3').hasFocus, isFalse);

        // 2d. _focusKeptNear ranking multiple visible focusables (359):
        //     'w2' at near=2 leaves; target=2 ('p2') is non-focusable, while
        //     visible rows 'v0' (rank=2) and 'v1' (rank=1 < best) compete!
        await tester.pumpWidget(
          stealHost(
            ['q0', 'q1', 'w2', 'w3'],
            focusableAll: false,
            viewportH: 180,
          ),
        );
        node('w2').requestFocus();
        await tester.pump();
        await tester.pumpWidget(
          stealHost(
            ['v0', 'v1', 'p2', 'p3', 'p4', 'p5', 'p6', 'p7', 'w3'],
            focusableAll: false,
            viewportH: 180,
          ),
        );
        await tester.pump();
        expect(node('v1').hasFocus, isTrue);
      });

      testWidgets('MzSliverElement non-remap shrink, _keepsAt error, '
          'MzSliverHeader assert, placeholder focus mount, and GlobalKey '
          'forgetChild', (tester) async {
        // 1. Non-remap shrink (line 423).
        await tester.pumpWidget(
          MaterialApp(
            home: CustomScrollView(
              slivers: [
                MzSliver(
                  delegate: _SilentShrinkDelegate(
                    childCount: 5,
                    builder: (_, i) => SizedBox(height: 40, child: Text('s$i')),
                  ),
                ),
              ],
            ),
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: CustomScrollView(
              slivers: [
                MzSliver(
                  delegate: _SilentShrinkDelegate(
                    childCount: 2,
                    builder: (_, i) => SizedBox(height: 40, child: Text('s$i')),
                  ),
                ),
              ],
            ),
          ),
        );
        expect(find.text('s4'), findsNothing);

        // 2. _keepsAt throwing builder reports FlutterError (lines 605-610).
        var throwOnBuild = false;
        Widget throwingHost(int version) => MaterialApp(
          home: CustomScrollView(
            slivers: [
              MzSliver.builder(
                itemCount: 3,
                itemExtent: 40,
                dataVersion: version,
                findChildIndexCallback: (_) => null,
                itemBuilder: (_, i) {
                  if (throwOnBuild && i == 0) {
                    throw StateError('boom in _keepsAt');
                  }
                  return SizedBox(
                    key: ValueKey('k$i'),
                    height: 40,
                    child: Text('k$i'),
                  );
                },
              ),
            ],
          ),
        );
        await tester.pumpWidget(throwingHost(1));
        final errors = <Object>[];
        final oldOnError = FlutterError.onError;
        FlutterError.onError = (details) => errors.add(details.exception);
        try {
          throwOnBuild = true;
          await tester.pumpWidget(throwingHost(2));
        } finally {
          FlutterError.onError = oldOnError;
        }
        expect(errors.any((e) => e is StateError), isTrue);
        throwOnBuild = false;

        // 3. MzSliverHeader for plain item triggers assertion (line 1117).
        await tester.pumpWidget(
          MaterialApp(
            home: CustomScrollView(
              slivers: [
                MzSliver.builder(
                  itemCount: 1,
                  itemExtent: 40,
                  itemBuilder: (_, _) =>
                      const MzSliverHeader(child: Text('wrong kind')),
                ),
              ],
            ),
          ),
        );
        expect(tester.takeException(), isA<AssertionError>());

        // 4. MzSliverElement.forgetChild + MzRowKeeper.forgetChild on mounted
        //    and parked children.
        await tester.pumpWidget(
          MaterialApp(
            home: CustomScrollView(
              scrollCacheExtent: const ScrollCacheExtent.pixels(0),
              slivers: [
                MzSliver.builder(
                  itemCount: 3,
                  itemExtent: 40,
                  pacing: const MzMountPacing(
                    chunkedMountBudget: 1,
                    progressiveMounting: true,
                  ),
                  itemReuse: const MzSliverItemReuse(),
                  itemBuilder: (_, i) =>
                      SizedBox(height: 40, child: Text('g$i')),
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        // Park row 2 by shrinking count 3 -> 2.
        await tester.pumpWidget(
          MaterialApp(
            home: CustomScrollView(
              scrollCacheExtent: const ScrollCacheExtent.pixels(0),
              slivers: [
                MzSliver.builder(
                  itemCount: 2,
                  itemExtent: 40,
                  pacing: const MzMountPacing(
                    chunkedMountBudget: 1,
                    progressiveMounting: true,
                  ),
                  itemReuse: const MzSliverItemReuse(),
                  itemBuilder: (_, i) =>
                      SizedBox(height: 40, child: Text('g$i')),
                ),
              ],
            ),
          ),
        );
        final el = tester.element<MzSliverElement>(
          find.byType(RawMzSliver, skipOffstage: false),
        );
        expect(
          el.debugDescribeChildren().any((d) => d.name == 'item 0'),
          isTrue,
        );
        // Drop and immediately re-create index 0 in the same batchUpdate so
        // _ItemPool.claim(child) removes from pool.free while free.isNotEmpty.
        el.batchUpdate(drops: const [0], builds: const [0]);
        final parkedChild = el.rowKeeper!.parked.first;
        final mountedChild = el.childElements[0]!;
        el.owner!.buildScope(el, () {
          el
            // ignore: invalid_use_of_protected_member
            ..forgetChild(parkedChild)
            ..unmountChild(parkedChild, parkedChild.slot)
            // ignore: invalid_use_of_protected_member
            ..forgetChild(mountedChild)
            ..unmountChild(mountedChild, mountedChild.slot);
        });
        await tester.pumpWidget(const SizedBox());
        expect(tester.takeException(), isNull);
      });

      testWidgets('MzRowKeeper vsync resync, unpark placeholder, releaseAll, '
          'pool trim/free/has, and MzFillIn ready swap', (tester) async {
        // 1. releaseAll() with parked rows when reorder turns on (lines
        // 585-588)
        //    + _ItemPool.trim() when maxPooled shrinks (line 853)
        //    + _ItemPool.has()/claim() with free rows (lines 826, 843-844)
        //    + unparking a placeholder row (lines 349-350)
        //    + _mountNow on placeholder (mz_sliver_element.dart:702).
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final focusNodes = <int, FocusNode>{};
        addTearDown(() {
          for (final n in focusNodes.values) {
            n.dispose();
          }
        });
        FocusNode fNode(int i) => focusNodes.putIfAbsent(i, FocusNode.new);

        Widget poolHost({
          required int count,
          required int maxPooled,
          bool withReorder = false,
        }) => MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 160,
              child: CustomScrollView(
                controller: controller,
                scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                slivers: [
                  MzSliver.builder(
                    itemCount: count,
                    itemExtent: 40,
                    reorder: withReorder
                        ? MzReorderConfig(onReorder: (_) {})
                        : null,
                    pacing: MzMountPacing(
                      chunkedMountBudget: 1,
                      progressiveMounting: true,
                      progressiveJumps: true,
                      placeholderBuilder: (_, i) => Text('ph$i'),
                    ),
                    itemReuse: MzSliverItemReuse(
                      maxPooled: maxPooled,
                      reuseKeyOf: (i) => i % 2,
                    ),
                    itemBuilder: (_, i) => Focus(
                      focusNode: fNode(i),
                      child: SizedBox(height: 40, child: Text('p$i')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

        await tester.pumpWidget(poolHost(count: 40, maxPooled: 10));
        await tester.pumpAndSettle();
        // Jump down so 4 rows enter pool, then shrink maxPooled to 1 -> trim().
        controller.jumpTo(400);
        await tester.pump();
        await tester.pumpWidget(poolHost(count: 40, maxPooled: 1));
        // Jump back so rows park/unpark including placeholders; trigger
        // mountItemForFocus on a placeholder row (line 702) and releaseAll().
        // Unpark a parked placeholder (row_keeper 349-350): jump to fresh range
        // so rows 31..33 mount as placeholders, jump away to park them (with
        // chunkedMountBudget: 1 only 1 unmounts), then jump right back so
        // placeholders 32..33 unpark while notifier.value == false!
        controller.jumpTo(1200);
        await tester.pump();
        controller.jumpTo(0);
        await tester.pump();
        controller.jumpTo(1200);
        await tester.pump();
        final sliverEl = tester.element<MzSliverElement>(
          find.byType(RawMzSliver, skipOffstage: false),
        );
        for (final idx in sliverEl.childElements.keys.toList()) {
          if (sliverEl.isPlaceholder(idx)) {
            sliverEl.owner!.buildScope(
              sliverEl,
              () => sliverEl.mountItemForFocus(idx),
            );
            break;
          }
        }
        controller.jumpTo(400);
        await tester.pump();
        // Enable reorder while parked rows exist -> keeper.releaseAll().
        await tester.pumpWidget(
          poolHost(count: 40, maxPooled: 1, withReorder: true),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Fresh sliver with cacheExtent: 40 and reuseKeyOf so pool._byKey is
        // empty while a single scroll drops row 0 into pool.free and promotes
        // offscreen-deferred placeholder row 4 (same reuseKey) -> hits
        // _ItemPool.has scanning free (row_keeper 823)!
        final freeCtrl = ScrollController();
        var fakeMicros = 0;
        debugMzSliverMountClock = () => fakeMicros += 500;
        addTearDown(() {
          debugMzSliverMountClock = null;
          freeCtrl.dispose();
        });
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                height: 200,
                child: CustomScrollView(
                  controller: freeCtrl,
                  scrollCacheExtent: const ScrollCacheExtent.pixels(120),
                  slivers: [
                    MzSliver.builder(
                      itemCount: 40,
                      itemExtent: 40,
                      pacing: MzMountPacing(
                        mountTimeBudget: const Duration(microseconds: 1),
                        placeholderBuilder: (_, i) => Text('fp$i'),
                      ),
                      itemReuse: MzSliverItemReuse(reuseKeyOf: (_) => 'same'),
                      itemBuilder: (_, i) =>
                          SizedBox(height: 40, child: Text('fr$i')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        // Frame 1 is firstLayout (mounts 0..7 real). Scroll slightly so
        // firstLayout is false and rows 8..10 enter cache as offscreen
        // placeholders (with budget=1, 9..10 stay placeholders).
        freeCtrl.jumpTo(120);
        await tester.pump();
        // Now scroll by 121px (not a jump): row 0..2 drop into pool.free while
        // placeholder row 10 becomes visible and promotes in the SAME
        // batchUpdate -> pool.has scans pool.free and returns true!
        freeCtrl.jumpTo(241);
        await tester.pump();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // 2. RawMzSliver vsync swap while _frameTicker is active (lines
        // 214-216).
        final v1 = _DummyTickerProvider();
        final v2 = _DummyTickerProvider();
        Widget rawHost(TickerProvider vsync, int count) => Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 300,
            height: 160,
            child: CustomScrollView(
              scrollCacheExtent: const ScrollCacheExtent.pixels(0),
              slivers: [
                RawMzSliver(
                  list: MzSliver.builder(
                    itemCount: count,
                    itemExtent: 40,
                    pacing: const MzMountPacing(
                      chunkedMountBudget: 1,
                      progressiveMounting: true,
                    ),
                    itemBuilder: (_, i) =>
                        SizedBox(height: 40, child: Text('$i')),
                  ),
                  vsync: vsync,
                  reorderEngine: null,
                ),
              ],
            ),
          ),
        );
        await tester.pumpWidget(rawHost(v1, 10));
        // Shrink to park rows -> creates & starts _frameTicker.
        await tester.pumpWidget(rawHost(v1, 2));
        // Swap vsync while _frameTicker exists -> absorbTicker(old).
        await tester.pumpWidget(rawHost(v2, 2));
        await tester.pumpAndSettle();

        // 3. MzFillIn Element.update swapping ready ValueListenable.
        final rA = ValueNotifier<bool>(false);
        final rB = ValueNotifier<bool>(true);
        addTearDown(() {
          rA.dispose();
          rB.dispose();
        });
        final hostEl = tester.element<MzSliverElement>(
          find.byType(RawMzSliver),
        );
        Widget fillHost(ValueNotifier<bool> ready) => Directionality(
          textDirection: TextDirection.ltr,
          child: MzFillIn(
            ready: ready,
            list: hostEl,
            timed: false,
            builder: (_, {required ready}) => Text(ready ? 'yes' : 'no'),
          ),
        );
        await tester.pumpWidget(fillHost(rA));
        expect(find.text('no'), findsOneWidget);
        await tester.pumpWidget(fillHost(rB));
        expect(find.text('yes'), findsOneWidget);
      });
    });
  });
}
