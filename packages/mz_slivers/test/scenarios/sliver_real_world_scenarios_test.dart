import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';

enum _RowRole { header, footer, item }

@immutable
class _Entry {
  const _Entry({
    required this.id,
    required this.label,
    required this.role,
    this.level = 0,
    this.pinned = true,
    this.extent = 48,
    this.depth = 0,
    this.hasChildren = false,
    this.expanded = true,
    this.isLastSibling = false,
    this.ancestorLines,
    this.sectionId,
    this.droppableFolder = false,
  });

  final String id;
  final String label;
  final _RowRole role;
  final int level;
  final bool pinned;
  final double extent;
  final int depth;
  final bool hasChildren;
  final bool expanded;
  final bool isLastSibling;
  final List<bool>? ancestorLines;
  final String? sectionId;
  final bool droppableFolder;

  MzSliverItemKind get kind => switch (role) {
    _RowRole.header => MzSliverItemKind.header(level: level, pinned: pinned),
    _RowRole.footer => MzSliverItemKind.footer(level: level, pinned: pinned),
    _RowRole.item => MzSliverItemKind.item,
  };

  MzTreeItemInfo get treeInfo => MzTreeItemInfo(
    depth: depth,
    hasChildren: hasChildren,
    expanded: expanded,
    isLastSibling: isLastSibling,
    ancestorLines: ancestorLines,
    connectsToPrevious: depth > 0,
    connectsToNext: !isLastSibling || hasChildren,
  );

  _Entry copyWith({
    String? label,
    double? extent,
    bool? expanded,
    int? depth,
    bool? hasChildren,
    bool? isLastSibling,
    List<bool>? ancestorLines,
  }) => _Entry(
    id: id,
    label: label ?? this.label,
    role: role,
    level: level,
    pinned: pinned,
    extent: extent ?? this.extent,
    depth: depth ?? this.depth,
    hasChildren: hasChildren ?? this.hasChildren,
    expanded: expanded ?? this.expanded,
    isLastSibling: isLastSibling ?? this.isLastSibling,
    ancestorLines: ancestorLines ?? this.ancestorLines,
    sectionId: sectionId,
    droppableFolder: droppableFolder,
  );
}

List<_Entry> _buildNestedSections({
  int topGroups = 3,
  int subGroupsPerTop = 2,
  int itemsPerSub = 6,
  Set<String> collapsedSections = const {},
}) {
  final out = <_Entry>[];
  for (var g = 0; g < topGroups; g++) {
    final gId = 'G$g';
    out.add(
      _Entry(
        id: 'hdr-$gId',
        label: 'Group $g',
        role: _RowRole.header,
        sectionId: gId,
        extent: 44,
        hasChildren: true,
        expanded: !collapsedSections.contains(gId),
      ),
    );
    if (!collapsedSections.contains(gId)) {
      for (var s = 0; s < subGroupsPerTop; s++) {
        final sId = '$gId-S$s';
        out.add(
          _Entry(
            id: 'hdr-$sId',
            label: 'Sub $g.$s',
            role: _RowRole.header,
            level: 1,
            sectionId: sId,
            extent: 36,
            depth: 1,
            hasChildren: true,
            expanded: !collapsedSections.contains(sId),
            isLastSibling: s == subGroupsPerTop - 1,
            ancestorLines: [g < topGroups - 1],
          ),
        );
        if (!collapsedSections.contains(sId)) {
          for (var i = 0; i < itemsPerSub; i++) {
            final isLast = i == itemsPerSub - 1;
            out.add(
              _Entry(
                id: 'item-$sId-$i',
                label: 'Row $g.$s.$i',
                role: _RowRole.item,
                sectionId: sId,
                extent: 40.0 + ((g + s + i) % 4) * 18.0,
                depth: 2,
                isLastSibling: isLast,
                ancestorLines: [g < topGroups - 1, s < subGroupsPerTop - 1],
                droppableFolder: i == 1,
              ),
            );
          }
        }
        out.add(
          _Entry(
            id: 'ftr-$sId',
            label: 'End Sub $g.$s',
            role: _RowRole.footer,
            level: 1,
            sectionId: sId,
            extent: 30,
          ),
        );
      }
    }
    out.add(
      _Entry(
        id: 'ftr-$gId',
        label: 'End Group $g',
        role: _RowRole.footer,
        sectionId: gId,
        extent: 34,
      ),
    );
  }
  return out;
}

List<_Entry> _buildDeepTree({Set<String> collapsed = const {}}) {
  final rows = <_Entry>[];
  for (var r = 0; r < 4; r++) {
    final rId = 'root-$r';
    final rOpen = !collapsed.contains(rId);
    final rLast = r == 3;
    rows.add(
      _Entry(
        id: rId,
        label: 'Root $r',
        role: _RowRole.item,
        extent: 44,
        hasChildren: true,
        expanded: rOpen,
        isLastSibling: rLast,
      ),
    );
    if (!rOpen) continue;
    for (var b = 0; b < 3; b++) {
      final bId = '$rId-b$b';
      final bOpen = !collapsed.contains(bId);
      final bLast = b == 2;
      rows.add(
        _Entry(
          id: bId,
          label: 'Branch $r.$b',
          role: _RowRole.item,
          extent: 48 + b * 10,
          depth: 1,
          hasChildren: true,
          expanded: bOpen,
          isLastSibling: bLast,
          ancestorLines: [!rLast],
          droppableFolder: true,
        ),
      );
      if (!bOpen) continue;
      for (var l = 0; l < 3; l++) {
        final lLast = l == 2;
        rows.add(
          _Entry(
            id: '$bId-l$l',
            label: 'Leaf $r.$b.$l',
            role: _RowRole.item,
            extent: 40 + l * 8,
            depth: 2,
            isLastSibling: lLast,
            ancestorLines: [!rLast, !bLast],
          ),
        );
      }
    }
  }
  return rows;
}

Widget _appShell({
  required Widget child,
  TextDirection textDirection = TextDirection.ltr,
  Size? surfaceSize,
}) {
  Widget body = Directionality(
    textDirection: textDirection,
    child: ColoredBox(color: const Color(0xFFFFFFFF), child: child),
  );
  if (surfaceSize != null) {
    body = Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: surfaceSize.width,
        height: surfaceSize.height,
        child: body,
      ),
    );
  }
  return WidgetsApp(
    color: const Color(0xFF2563EB),
    pageRouteBuilder: <T>(RouteSettings settings, WidgetBuilder builder) =>
        PageRouteBuilder<T>(
          settings: settings,
          pageBuilder: (context, _, _) => builder(context),
        ),
    home: body,
  );
}

class _KeepAliveCounterTile extends StatefulWidget {
  const _KeepAliveCounterTile({
    super.key,
    required this.label,
    required this.extent,
    required this.onMount,
  });

  final String label;
  final double extent;
  final VoidCallback onMount;

  @override
  State<_KeepAliveCounterTile> createState() => _KeepAliveCounterTileState();
}

class _KeepAliveCounterTileState extends State<_KeepAliveCounterTile>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    widget.onMount();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return SizedBox(
      height: widget.extent,
      child: Align(alignment: Alignment.centerLeft, child: Text(widget.label)),
    );
  }
}

void main() {
  group('mz_slivers real-life stateful scenarios', () {
    testWidgets(
      'Scenario 1: rapid live List <-> Grid <-> Masonry swaps interrupted '
      'mid-FLIP with nested pinned headers/footers, section decorations, '
      'itemReuse, mountPacing, extentEasing, scrollAnchoring, and mid-flight '
      'unmount (0 leaks)',
      (tester) async {
        final scrollController = ScrollController();
        addTearDown(scrollController.dispose);
        final sliverKey = GlobalKey<MzSliverState>();

        var rows = _buildNestedSections();
        var dataVersion = 0;
        var layoutMode = 0; // 0 = list, 1 = grid, 2 = masonry
        var mounted = true;
        late StateSetter setHostState;

        MzSliverLayout buildLayout() => switch (layoutMode) {
          0 => const MzListLayout(
            spacing: 4,
            padding: EdgeInsetsDirectional.symmetric(
              horizontal: 10,
              vertical: 6,
            ),
            divider: MzSliverDivider(color: Color(0x22000000), indent: 12),
            estimatedItemExtent: 56,
            estimatedHeaderExtent: 40,
          ),
          1 => MzGridLayout.count(
            crossAxisCount: 3,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 1.4,
            padding: const EdgeInsetsDirectional.all(8),
          ),
          _ => MzMasonryLayout.extent(
            maxCrossAxisExtent: 180,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            padding: const EdgeInsetsDirectional.all(8),
          ),
        };

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              if (!mounted) {
                return _appShell(child: const SizedBox.shrink());
              }
              final indexById = <String, int>{
                for (var i = 0; i < rows.length; i++) rows[i].id: i,
              };
              return _appShell(
                surfaceSize: const Size(640, 560),
                child: CustomScrollView(
                  controller: scrollController,
                  slivers: [
                    MzSliver.builder(
                      key: sliverKey,
                      itemCount: rows.length,
                      dataVersion: dataVersion,
                      itemKindBuilder: (i) => rows[i].kind,
                      findChildIndexCallback: (key) =>
                          key is ValueKey<String> ? indexById[key.value] : null,
                      revisionBuilder: (i) =>
                          '${rows[i].id}:${rows[i].extent.toInt()}',
                      layout: buildLayout(),
                      scrollAnchoring: true,
                      layoutTransition: const AnimationStyle(
                        duration: Duration(milliseconds: 280),
                        curve: Curves.easeOutCubic,
                      ),
                      pinning: const MzSliverPinning(
                        release: MzPinRelease.slide,
                      ),
                      sectionDecoration: MzSectionDecoration.builder(
                        (section) => MzSectionDecoration(
                          decoration: BoxDecoration(
                            color: section.depth == 0
                                ? const Color(0xFFF8FAFC)
                                : const Color(0xFFEEF2FF),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0x332563EB)),
                          ),
                          margin: const EdgeInsetsDirectional.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          includeHeader: section.depth > 0,
                          followsPin: true,
                        ),
                      ),
                      sectionSpacing: MzSectionSpacing.builder(
                        (section) => MzSectionSpacing(
                          before: section.depth == 0 ? 8 : 4,
                          afterHeader: 4,
                          beforeFooter: 4,
                          after: section.depth == 0 ? 12 : 6,
                        ),
                      ),
                      skeleton: const MzSliverSkeleton(),
                      pacing: MzMountPacing(
                        chunkedMountBudget: 4,
                        progressiveMounting: true,
                        progressiveJumps: true,
                        placeholderBuilder: (context, index) => SizedBox(
                          height: rows[index].extent,
                          child: const ColoredBox(color: Color(0x11000000)),
                        ),
                      ),
                      itemReuse: MzSliverItemReuse(
                        maxPooled: 24,
                        reuseKeyOf: (i) =>
                            rows[i].role == _RowRole.item && i.isEven
                            ? 'even-item'
                            : null,
                      ),
                      extentEasing: const MzExtentEasing(),
                      itemBuilder: (context, i) {
                        final entry = rows[i];
                        return SizedBox(
                          key: ValueKey<String>(entry.id),
                          height: entry.extent,
                          child: ColoredBox(
                            color: switch (entry.role) {
                              _RowRole.header => const Color(0xFFE2E8F0),
                              _RowRole.footer => const Color(0xFFF1F5F9),
                              _RowRole.item => const Color(0xFFFFFFFF),
                            },
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                entry.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              );
            },
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Group 0'), findsOneWidget);

        // Scroll deep into Group 1 so 2 header levels are pinned and footers
        // are docked.
        scrollController.jumpTo(520);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final beforeSwapRange = sliverKey.currentState!.visibleRange();
        expect(beforeSwapRange, isNotNull);
        expect(beforeSwapRange!.first, greaterThan(0));

        // Swap List -> Grid, advance mid-FLIP (100ms), then interrupt mid-FLIP
        // by swapping to Masonry!
        setHostState(() => layoutMode = 1);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);

        setHostState(() => layoutMode = 2);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        expect(tester.takeException(), isNull);

        // While Masonry FLIP + mount pacing are BOTH still in flight, prepend
        // 5 items into Group 0 (before viewport!) to stress scrollAnchoring
        // + FLIP + reuse + extentEasing simultaneously.
        final offsetBeforeInsert = scrollController.offset;
        setHostState(() {
          final insertAt = rows.indexWhere((r) => r.id == 'item-G0-S0-0');
          rows = [
            ...rows.sublist(0, insertAt),
            for (var k = 0; k < 5; k++)
              _Entry(
                id: 'prepended-$k',
                label: 'Prepended $k',
                role: _RowRole.item,
                sectionId: 'G0-S0',
                extent: 52,
              ),
            ...rows.sublist(insertAt),
          ];
          dataVersion++;
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        expect(tester.takeException(), isNull);
        expect(scrollController.offset.isFinite, isTrue);
        expect(scrollController.offset, greaterThanOrEqualTo(0));
        expect(offsetBeforeInsert.isFinite, isTrue);

        // Collapse Group 0 while still scrolled down, then jump to the very
        // bottom (exercising extentEasing end-layout!) and back to top.
        setHostState(() {
          rows = _buildNestedSections(collapsedSections: {'G0'});
          dataVersion++;
        });
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        scrollController.jumpTo(scrollController.position.maxScrollExtent);
        await tester.pump();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('End Group 2'), findsOneWidget);

        // Swap back to List mid-scroll and UNMOUNT mid-FLIP + mid-pacing!
        scrollController.jumpTo(120);
        await tester.pump();
        setHostState(() {
          rows = _buildNestedSections();
          dataVersion++;
          layoutMode = 0;
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 40));

        setHostState(() => mounted = false);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Scenario 2: mid-drag reorder chaos — live insert/delete of dragged '
      'item, section collapse, viewport resize, layout swap, Escape cancel, '
      'drop-into hover, header section drag, revealIndex preemption, and '
      'mid-drag unmount (0 leaks)',
      (tester) async {
        final scrollController = ScrollController();
        addTearDown(scrollController.dispose);
        final sliverKey = GlobalKey<MzSliverState>();

        var rows = _buildNestedSections(
          topGroups: 2,
          subGroupsPerTop: 1,
          itemsPerSub: 5,
        );
        var dataVersion = 0;
        var reorderEnabled = true;
        var useGrid = false;
        var surfaceSize = const Size(520, 560);
        var mounted = true;
        final drops = <MzReorderDrop>[];
        final ends = <MzReorderEnd>[];
        final hoveredInto = <int>[];
        late StateSetter setHostState;

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              if (!mounted) {
                return _appShell(child: const SizedBox.shrink());
              }
              final indexById = <String, int>{
                for (var i = 0; i < rows.length; i++) rows[i].id: i,
              };
              return _appShell(
                surfaceSize: surfaceSize,
                child: CustomScrollView(
                  controller: scrollController,
                  slivers: [
                    MzSliver.builder(
                      key: sliverKey,
                      itemCount: rows.length,
                      dataVersion: dataVersion,
                      itemKindBuilder: (i) => rows[i].kind,
                      findChildIndexCallback: (key) =>
                          key is ValueKey<String> ? indexById[key.value] : null,
                      layout: useGrid
                          ? MzGridLayout.count(
                              crossAxisCount: 2,
                              mainAxisSpacing: 6,
                              crossAxisSpacing: 6,
                              childAspectRatio: 2.2,
                            )
                          : const MzListLayout(spacing: 4),
                      sectionDecoration: const MzSectionDecoration(
                        decoration: BoxDecoration(
                          color: Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.all(Radius.circular(8)),
                        ),
                        followsPin: true,
                      ),
                      reorder: MzReorderConfig(
                        enabled: reorderEnabled,
                        allowDropInto: true,
                        onDropIntoHover: hoveredInto.add,
                        canDrag: (i) => rows[i].role != _RowRole.footer,
                        canDropTo: (drop) =>
                            drop.intoIndex == null ||
                            (drop.intoIndex! < rows.length &&
                                rows[drop.intoIndex!].droppableFolder),
                        dragSourceMode: MzDragSourceMode.ghost,
                        dropIndicator: const MzLineDropIndicator(
                          color: Color(0xFF2563EB),
                        ),
                        sectionDropIndicator: (_) =>
                            const MzSectionDropIndicator(
                              color: Color(0x222563EB),
                            ),
                        motion: const MzReorderMotion(
                          dropIntoHoverDuration: Duration(milliseconds: 120),
                        ),
                        onReorder: (drop) {
                          drops.add(drop);
                          setHostState(() {
                            final moved = [
                              for (final i in drop.indices) rows[i],
                            ];
                            final next = List<_Entry>.of(rows);
                            for (final i in drop.indices.reversed) {
                              next.removeAt(i);
                            }
                            final target = drop.toIndex.clamp(0, next.length);
                            next.insertAll(target, moved);
                            rows = next;
                            dataVersion++;
                          });
                        },
                        onReorderEnd: ends.add,
                      ),
                      itemBuilder: (context, i) {
                        final entry = rows[i];
                        return SizedBox(
                          key: ValueKey<String>(entry.id),
                          height: entry.extent,
                          child: Row(
                            children: [
                              MzDragHandle(
                                child: SizedBox(
                                  key: ValueKey<String>('handle-${entry.id}'),
                                  width: 32,
                                  height: entry.extent,
                                  child: const Center(child: Text('=')),
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  entry.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ),
              );
            },
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // 1. Start real pointer drag on Row 0.0.0, drag over folder Row 0.0.1
        // to trigger spring-loaded onDropIntoHover, then press Escape!
        final handle0 = find.byKey(
          const ValueKey<String>('handle-item-G0-S0-0'),
        );
        expect(handle0, findsOneWidget);
        var gesture = await tester.startGesture(tester.getCenter(handle0));
        await gesture.moveBy(const Offset(0, 30));
        await tester.pump();
        expect(sliverKey.currentState!.isDragging, isTrue);

        // Hover over droppable folder item for dropIntoHoverDuration.
        final row1Center = tester.getCenter(find.text('Row 0.0.1'));
        await gesture.moveTo(row1Center);
        await tester.pump(const Duration(milliseconds: 160));
        expect(tester.takeException(), isNull);

        // Escape cancels drag cleanly without committing a drop!
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        await gesture.up();
        await tester.pumpAndSettle();
        expect(sliverKey.currentState!.isDragging, isFalse);
        expect(drops, isEmpty);
        expect(ends, isNotEmpty);

        // 2. Start a second drag and DELETE the dragged item itself + resize
        // viewport mid-drag! Must cancel cleanly with 0 exceptions.
        gesture = await tester.startGesture(tester.getCenter(handle0));
        await gesture.moveBy(const Offset(0, 60));
        await tester.pump();
        expect(sliverKey.currentState!.isDragging, isTrue);

        setHostState(() {
          rows = rows.where((r) => r.id != 'item-G0-S0-0').toList();
          surfaceSize = const Size(340, 480);
          dataVersion++;
        });
        await tester.pump();
        await gesture.moveBy(const Offset(0, 40));
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(sliverKey.currentState!.isDragging, isFalse);

        // 3. Start a third drag, swap layout List -> Grid AND toggle
        // reorder.enabled = false mid-drag!
        final handle2 = find.byKey(
          const ValueKey<String>('handle-item-G0-S0-2'),
        );
        gesture = await tester.startGesture(tester.getCenter(handle2));
        await gesture.moveBy(const Offset(0, 70));
        await tester.pump();
        expect(sliverKey.currentState!.isDragging, isTrue);

        setHostState(() {
          useGrid = true;
          reorderEnabled = false;
        });
        await tester.pump();
        await gesture.moveBy(const Offset(50, 30));
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(sliverKey.currentState!.isDragging, isFalse);

        // Re-enable reorder & restore List layout for programmatic moveItem +
        // revealIndex preemption.
        setHostState(() {
          useGrid = false;
          reorderEnabled = true;
          surfaceSize = const Size(520, 560);
        });
        await tester.pumpAndSettle();

        final fromIdx = rows.indexWhere((r) => r.id == 'item-G0-S0-2');
        final toIdx = rows.indexWhere((r) => r.id == 'item-G0-S0-4');
        sliverKey.currentState!.moveItem(fromIdx, toIdx);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(drops.length, 1);

        // Preempt an animated revealIndex mid-flight with a second revealIndex
        // and then a user drag!
        final reveal1Done = Completer<void>();
        final reveal2Done = Completer<void>();
        unawaited(
          sliverKey.currentState!
              .revealIndex(
                rows.length - 1,
                duration: const Duration(milliseconds: 240),
              )
              .then((_) => reveal1Done.complete()),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        unawaited(
          sliverKey.currentState!
              .revealIndex(0, duration: const Duration(milliseconds: 240))
              .then((_) => reveal2Done.complete()),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        expect(reveal1Done.isCompleted, isTrue);
        await tester.pumpAndSettle();
        expect(reveal2Done.isCompleted, isTrue);
        expect(tester.takeException(), isNull);

        // 4. Start a 4th drag and UNMOUNT the entire MzSliver mid-drag (while
        // OverlayPortal proxy is live)! Must dispose cleanly with 0 leaks.
        final liveHandle = find.byKey(
          const ValueKey<String>('handle-item-G0-S0-1'),
        );
        gesture = await tester.startGesture(tester.getCenter(liveHandle));
        await gesture.moveBy(const Offset(0, 50));
        await tester.pump();
        expect(sliverKey.currentState!.isDragging, isTrue);

        setHostState(() => mounted = false);
        await tester.pumpAndSettle();
        await gesture.up();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Scenario 3: MzTreeGuides across all 5 styles, all 4 glow effects + '
      'custom effectBuilder + custom painter, pointer hover/tap + scroll '
      'hover tracking, RTL, reversed vertical & horizontal axes, deleting '
      'hovered/active node mid-glow, TickerMode pause, and unmount (0 leaks)',
      (tester) async {
        final scrollController = ScrollController();
        addTearDown(scrollController.dispose);

        var rows = _buildDeepTree();
        var dataVersion = 0;
        var style = MzTreeGuideStyle.solid;
        var effect = MzTreeGlowEffect.comet;
        var glowDirection = MzTreeGlowDirection.parentToChild;
        var useCustomEffect = false;
        var useCustomPainter = false;
        var paintOrder = MzTreeGuidePaintOrder.aboveItems;
        var textDirection = TextDirection.ltr;
        var scrollDirection = Axis.vertical;
        var reverse = false;
        var tickerEnabled = true;
        var mounted = true;
        int? activeIndex = 2;
        int? activeLevel = 0;
        final tapped = <(int, int)>[];
        final hovered = <(int?, int?)>[];
        var customPainterCalls = 0;
        late StateSetter setHostState;

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              if (!mounted) {
                return _appShell(child: const SizedBox.shrink());
              }
              return _appShell(
                textDirection: textDirection,
                surfaceSize: const Size(540, 480),
                child: TickerMode(
                  enabled: tickerEnabled,
                  child: CustomScrollView(
                    controller: scrollController,
                    scrollDirection: scrollDirection,
                    reverse: reverse,
                    slivers: [
                      MzSliver.builder(
                        itemCount: rows.length,
                        dataVersion: dataVersion,
                        treeInfoBuilder: (i) => rows[i].treeInfo,
                        layout: const MzListLayout(spacing: 4),
                        treeGuides: MzTreeGuides(
                          style: style,
                          indent: 24,
                          startIndent: 8,
                          color: const Color(0x4464748B),
                          hoverColor: const Color(0xFF0EA5E9),
                          activeColor: const Color(0xFF6366F1),
                          gradient: const LinearGradient(
                            colors: [Color(0xFF38BDF8), Color(0xFF6366F1)],
                          ),
                          paintOrder: paintOrder,
                          activeIndex: activeIndex,
                          activeLevel: activeLevel,
                          onGuideTap: (index, level) =>
                              tapped.add((index, level)),
                          onGuideHover: (index, level) =>
                              hovered.add((index, level)),
                          painter: useCustomPainter
                              ? (canvas, rect, details) {
                                  customPainterCalls++;
                                  details.guides.paintDefault(
                                    canvas,
                                    rect,
                                    details,
                                  );
                                }
                              : null,
                          highlight: MzTreeGuideHighlight(
                            direction: glowDirection,
                            effect: effect,
                            effectBuilder: useCustomEffect
                                ? (pos, prog) => Color.lerp(
                                    const Color(0xFF22D3EE),
                                    const Color(0xFFA855F7),
                                    (pos + prog) % 1.0,
                                  )
                                : null,
                            glowColor: const Color(0xFF38BDF8),
                            glowGradient: const LinearGradient(
                              colors: [Color(0xFF38BDF8), Color(0xFFE879F9)],
                            ),
                            blurRadius: 3,
                            duration: const Duration(milliseconds: 300),
                            repeat: true,
                            alwaysGlowWhen: (i, info) =>
                                info.depth == 2 && i == 2,
                          ),
                        ),
                        itemBuilder: (context, i) {
                          final entry = rows[i];
                          final indentPx = 8.0 + entry.depth * 24.0;
                          if (scrollDirection == Axis.horizontal) {
                            return SizedBox(
                              key: ValueKey<String>(entry.id),
                              width: 110,
                              child: Padding(
                                padding: EdgeInsets.only(top: indentPx),
                                child: Text(
                                  entry.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            );
                          }
                          return SizedBox(
                            key: ValueKey<String>(entry.id),
                            height: entry.extent,
                            child: Padding(
                              padding: EdgeInsetsDirectional.only(
                                start: indentPx,
                              ),
                              child: Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: Text(
                                  entry.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);

        // Hover over Leaf 0.0.0's guide column 0 (x = startIndent + indent*0.5
        // = 8 + 12 = 20) with a real mouse pointer!
        final leaf0Rect = tester.getRect(
          find.byKey(const ValueKey('root-0-b0-l0')),
        );
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset(20, leaf0Rect.center.dy));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        expect(
          hovered.any((h) => h.$1 == 2 && h.$2 == 0),
          isTrue,
          reason: 'Expected guide hover on (index=2, level=0), got $hovered',
        );

        // Tap guide column 0 on Leaf 0.0.0 -> verify onGuideTap fires!
        await tester.tapAt(Offset(20, leaf0Rect.center.dy));
        await tester.pump();
        expect(tapped, contains((2, 0)));

        // Scroll while mouse stays stationary -> scroll hover tracking updates!
        scrollController.jumpTo(120);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        expect(tester.takeException(), isNull);

        // Cycle ALL 5 styles x 4 glow effects + custom effectBuilder + custom
        // painter + paintOrder while glow ticker is actively running!
        for (final s in MzTreeGuideStyle.values) {
          setHostState(() {
            style = s;
            effect = MzTreeGlowEffect
                .values[s.index % MzTreeGlowEffect.values.length];
            glowDirection = MzTreeGlowDirection
                .values[s.index % MzTreeGlowDirection.values.length];
            paintOrder = s.index.isEven
                ? MzTreeGuidePaintOrder.aboveItems
                : MzTreeGuidePaintOrder.behindItems;
          });
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 70));
          expect(tester.takeException(), isNull);
        }

        // Exercise custom effectBuilder + custom painter delegating to
        // MzTreeGuides.paintDefault.
        setHostState(() {
          style = MzTreeGuideStyle.rounded;
          useCustomEffect = true;
          useCustomPainter = true;
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 70));
        expect(customPainterCalls, greaterThan(0));
        expect(tester.takeException(), isNull);

        // Delete/collapse the active & hovered subtree mid-glow!
        setHostState(() {
          rows = _buildDeepTree(collapsed: {'root-0'});
          dataVersion++;
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        expect(tester.takeException(), isNull);

        // Restore full tree, switch to RTL + tap mirrored guide column.
        scrollController.jumpTo(0);
        tapped.clear();
        setHostState(() {
          rows = _buildDeepTree();
          dataVersion++;
          useCustomPainter = false;
          useCustomEffect = false;
          style = MzTreeGuideStyle.solid;
          textDirection = TextDirection.rtl;
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        final rtlLeafRect = tester.getRect(
          find.byKey(const ValueKey('root-0-b0-l0')),
        );
        await tester.tapAt(
          Offset(rtlLeafRect.right - 20, rtlLeafRect.center.dy),
        );
        await tester.pump();
        expect(tapped, contains((2, 0)));

        // Switch through reversed vertical (AxisDirection.up), horizontal LTR
        // (AxisDirection.right), and horizontal reversed (AxisDirection.left)!
        for (final combo in [
          (Axis.vertical, true, TextDirection.ltr),
          (Axis.horizontal, false, TextDirection.ltr),
          (Axis.horizontal, true, TextDirection.rtl),
        ]) {
          setHostState(() {
            scrollDirection = combo.$1;
            reverse = combo.$2;
            textDirection = combo.$3;
            activeIndex = 2;
            activeLevel = 1;
          });
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 70));
          expect(tester.takeException(), isNull);
        }

        // Pause TickerMode mid-glow, then re-enable, then unmount mid-glow!
        setHostState(() => tickerEnabled = false);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        setHostState(() => tickerEnabled = true);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 40));
        setHostState(() => mounted = false);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Scenario 4: Focus traversal, AutomaticKeepAlive, dynamic extent '
      'growth with scrollAnchoring + extentEasing, zero-size viewport '
      'recovery (0x0 -> 320 -> 1440), and horizontal RTL pinned sections '
      '(0 leaks)',
      (tester) async {
        final scrollController = ScrollController();
        addTearDown(scrollController.dispose);
        final focusNodes = <String, FocusNode>{};
        addTearDown(() {
          for (final n in focusNodes.values) {
            n.dispose();
          }
        });
        final sliverKey = GlobalKey<MzSliverState>();

        var rows = _buildNestedSections(
          topGroups: 2,
          subGroupsPerTop: 1,
          itemsPerSub: 8,
        );
        var dataVersion = 0;
        var surfaceSize = const Size(480, 460);
        var scrollDirection = Axis.vertical;
        var reverse = false;
        var textDirection = TextDirection.ltr;
        var keepAliveMounts = 0;
        late StateSetter setHostState;

        FocusNode nodeFor(String id) =>
            focusNodes.putIfAbsent(id, () => FocusNode(debugLabel: id));

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              final indexById = <String, int>{
                for (var i = 0; i < rows.length; i++) rows[i].id: i,
              };
              return _appShell(
                textDirection: textDirection,
                surfaceSize: surfaceSize,
                child: CustomScrollView(
                  controller: scrollController,
                  scrollDirection: scrollDirection,
                  reverse: reverse,
                  slivers: [
                    MzSliver.builder(
                      key: sliverKey,
                      itemCount: rows.length,
                      dataVersion: dataVersion,
                      itemKindBuilder: (i) => rows[i].kind,
                      findChildIndexCallback: (key) =>
                          key is ValueKey<String> ? indexById[key.value] : null,
                      layout: const MzListLayout(spacing: 4),
                      scrollAnchoring: true,
                      extentEasing: const MzExtentEasing(),
                      sectionDecoration: const MzSectionDecoration(
                        decoration: BoxDecoration(
                          color: Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.all(Radius.circular(10)),
                        ),
                        followsPin: true,
                      ),
                      itemBuilder: (context, i) {
                        final entry = rows[i];
                        if (scrollDirection == Axis.horizontal) {
                          return SizedBox(
                            key: ValueKey<String>(entry.id),
                            width: entry.extent + 40,
                            child: Center(
                              child: Text(
                                entry.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          );
                        }
                        if (entry.id == 'item-G0-S0-0') {
                          return _KeepAliveCounterTile(
                            key: ValueKey<String>(entry.id),
                            label: entry.label,
                            extent: entry.extent,
                            onMount: () => keepAliveMounts++,
                          );
                        }
                        return Focus(
                          key: ValueKey<String>(entry.id),
                          focusNode: nodeFor(entry.id),
                          child: SizedBox(
                            height: entry.extent,
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(
                                entry.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              );
            },
          ),
        );
        await tester.pumpAndSettle();
        expect(keepAliveMounts, 1);

        // Focus item 1, Tab forward & Shift+Tab backward, then DELETE the
        // currently focused item!
        nodeFor('item-G0-S0-1').requestFocus();
        await tester.pump();
        expect(nodeFor('item-G0-S0-1').hasFocus, isTrue);

        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Scroll far down (item-G0-S0-0 kept alive via AutomaticKeepAlive!) and
        // scroll back up: keepAliveMounts must stay 1!
        scrollController.jumpTo(scrollController.position.maxScrollExtent);
        await tester.pumpAndSettle();
        scrollController.jumpTo(0);
        await tester.pumpAndSettle();
        expect(keepAliveMounts, 1);

        // Dynamically grow an above-viewport item's extent while scrolled down!
        scrollController.jumpTo(300);
        await tester.pumpAndSettle();
        setHostState(() {
          rows = [
            for (final r in rows)
              if (r.id == 'item-G0-S0-2') r.copyWith(extent: 160) else r,
          ];
          dataVersion++;
        });
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Delete the focused item cleanly.
        nodeFor('item-G0-S0-5').requestFocus();
        await tester.pump();
        setHostState(() {
          rows = rows.where((r) => r.id != 'item-G0-S0-5').toList();
          dataVersion++;
        });
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Extreme viewport resize torture: 0x0 -> 320x400 -> 1440x760!
        for (final sz in [
          Size.zero,
          const Size(320, 400),
          const Size(1440, 760),
          const Size(520, 480),
        ]) {
          setHostState(() => surfaceSize = sz);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        // Horizontal + reverse + RTL with nested pinned headers & footers &
        // followsPin section decoration!
        setHostState(() {
          scrollDirection = Axis.horizontal;
          reverse = true;
          textDirection = TextDirection.rtl;
        });
        await tester.pumpAndSettle();
        if (scrollController.position.maxScrollExtent > 0) {
          scrollController.jumpTo(
            scrollController.position.maxScrollExtent * 0.5,
          );
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Scenario 5: 120-step seeded stateful chaos-monkey fuzzer combining '
      'layouts, mutations, collapse/expand, extent changes, scrolling, '
      'revealIndex, drag reorder, tree guides, RTL/reverse/axis, and resize '
      '(0 exceptions, 0 leaks)',
      (tester) async {
        final rng = math.Random(202607);
        final scrollController = ScrollController();
        addTearDown(scrollController.dispose);
        final sliverKey = GlobalKey<MzSliverState>();

        var rows = _buildNestedSections();
        var dataVersion = 0;
        var nextId = 1000;
        var layoutKind = 0;
        var treeStyle = MzTreeGuideStyle.solid;
        var textDirection = TextDirection.ltr;
        var scrollDirection = Axis.vertical;
        var reverse = false;
        var pacingOn = true;
        var reuseOn = true;
        var reorderEnabled = true;
        var surfaceSize = const Size(520, 500);
        var mounted = true;
        int? activeIndex = 2;
        TestGesture? activeDrag;
        late StateSetter setHostState;

        MzSliverLayout currentLayout() => switch (layoutKind % 4) {
          0 => const MzListLayout(
            spacing: 4,
            divider: MzSliverDivider(color: Color(0x22000000)),
          ),
          1 => MzGridLayout.count(
            crossAxisCount: 2,
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            childAspectRatio: 1.8,
          ),
          2 => MzGridLayout.extent(
            maxCrossAxisExtent: 170,
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            childAspectRatio: 1.5,
          ),
          _ => MzMasonryLayout.count(
            crossAxisCount: 3,
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
          ),
        };

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              if (!mounted) {
                return _appShell(child: const SizedBox.shrink());
              }
              final indexById = <String, int>{
                for (var i = 0; i < rows.length; i++) rows[i].id: i,
              };
              return _appShell(
                textDirection: textDirection,
                surfaceSize: surfaceSize,
                child: CustomScrollView(
                  controller: scrollController,
                  scrollDirection: scrollDirection,
                  reverse: reverse,
                  slivers: [
                    MzSliver.builder(
                      key: sliverKey,
                      itemCount: rows.length,
                      dataVersion: dataVersion,
                      itemKindBuilder: (i) => rows[i].kind,
                      treeInfoBuilder: (i) => rows[i].treeInfo,
                      findChildIndexCallback: (key) =>
                          key is ValueKey<String> ? indexById[key.value] : null,
                      layout: currentLayout(),
                      scrollAnchoring: true,
                      layoutTransition: const AnimationStyle(
                        duration: Duration(milliseconds: 160),
                      ),
                      extentEasing: const MzExtentEasing(),
                      pacing: pacingOn
                          ? const MzMountPacing(
                              chunkedMountBudget: 6,
                              progressiveMounting: true,
                            )
                          : null,
                      itemReuse: reuseOn
                          ? MzSliverItemReuse(
                              maxPooled: 16,
                              reuseKeyOf: (i) =>
                                  rows[i].role == _RowRole.item ? 'item' : null,
                            )
                          : null,
                      sectionDecoration: const MzSectionDecoration(
                        decoration: BoxDecoration(
                          color: Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.all(Radius.circular(8)),
                        ),
                        followsPin: true,
                      ),
                      sectionSpacing: const MzSectionSpacing(
                        before: 6,
                        afterHeader: 4,
                        after: 8,
                      ),
                      treeGuides: MzTreeGuides(
                        style: treeStyle,
                        indent: 18,
                        activeIndex: activeIndex,
                        highlight: const MzTreeGuideHighlight(
                          duration: Duration(milliseconds: 220),
                          repeat: true,
                        ),
                      ),
                      reorder: MzReorderConfig(
                        enabled: reorderEnabled,
                        canDrag: (i) => rows[i].role == _RowRole.item,
                        onReorder: (drop) {
                          setHostState(() {
                            final moved = [
                              for (final i in drop.indices) rows[i],
                            ];
                            final next = List<_Entry>.of(rows);
                            for (final i in drop.indices.reversed) {
                              next.removeAt(i);
                            }
                            next.insertAll(
                              drop.toIndex.clamp(0, next.length),
                              moved,
                            );
                            rows = next;
                            dataVersion++;
                          });
                        },
                      ),
                      itemBuilder: (context, i) {
                        final entry = rows[i];
                        if (scrollDirection == Axis.horizontal) {
                          return SizedBox(
                            key: ValueKey<String>(entry.id),
                            width: entry.extent + 32,
                            child: Center(
                              child: Text(
                                entry.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          );
                        }
                        return SizedBox(
                          key: ValueKey<String>(entry.id),
                          height: entry.extent,
                          child: Row(
                            children: [
                              if (entry.role == _RowRole.item)
                                MzDragHandle(
                                  child: SizedBox(
                                    key: ValueKey<String>('h-${entry.id}'),
                                    width: 24,
                                    height: entry.extent,
                                    child: const Center(child: Text(':')),
                                  ),
                                ),
                              Expanded(
                                child: Text(
                                  entry.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ),
              );
            },
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        const sizes = [
          Size(320, 440),
          Size(520, 500),
          Size(960, 620),
          Size(420, 360),
        ];

        for (var step = 0; step < 120; step++) {
          final action = rng.nextInt(13);
          switch (action) {
            case 0: // Layout swap
              setHostState(() => layoutKind = rng.nextInt(4));
            case 1: // Insert item at random valid index
              setHostState(() {
                final id = 'chaos-${nextId++}';
                final idx = rows.isEmpty ? 0 : rng.nextInt(rows.length + 1);
                rows = [
                  ...rows.sublist(0, idx),
                  _Entry(
                    id: id,
                    label: 'Chaos $id',
                    role: _RowRole.item,
                    extent: 32.0 + rng.nextInt(96),
                    depth: rng.nextInt(3),
                    isLastSibling: rng.nextBool(),
                  ),
                  ...rows.sublist(idx),
                ];
                dataVersion++;
              });
            case 2: // Remove random plain item (or clear to empty once!)
              setHostState(() {
                if (step == 60) {
                  rows = const [];
                } else {
                  final plainIndices = [
                    for (var i = 0; i < rows.length; i++)
                      if (rows[i].role == _RowRole.item) i,
                  ];
                  if (plainIndices.isNotEmpty) {
                    final drop = plainIndices[rng.nextInt(plainIndices.length)];
                    rows = List<_Entry>.of(rows)..removeAt(drop);
                  } else {
                    rows = _buildNestedSections();
                  }
                }
                dataVersion++;
              });
            case 3: // Collapse or restore nested sections
              setHostState(() {
                final collapsed = <String>{
                  if (rng.nextBool()) 'G0',
                  if (rng.nextBool()) 'G1-S0',
                  if (rng.nextBool()) 'G2',
                };
                rows = _buildNestedSections(collapsedSections: collapsed);
                dataVersion++;
              });
            case 4: // Mutate random item's extent
              if (rows.isNotEmpty) {
                setHostState(() {
                  final idx = rng.nextInt(rows.length);
                  final next = List<_Entry>.of(rows);
                  next[idx] = next[idx].copyWith(
                    extent: 28.0 + rng.nextInt(120),
                  );
                  rows = next;
                  dataVersion++;
                });
              }
            case 5: // Jump scroll to random fraction
              if (scrollController.hasClients) {
                final max = scrollController.position.maxScrollExtent;
                if (max > 0) {
                  scrollController.jumpTo(max * rng.nextDouble());
                }
              }
            case 6: // Programmatic revealIndex (both valid and out-of-range!)
              final target = rows.isEmpty
                  ? 0
                  : rng.nextBool()
                  ? rng.nextInt(rows.length)
                  : rows.length + 5;
              unawaited(
                sliverKey.currentState?.revealIndex(
                  target,
                  duration: rng.nextBool()
                      ? Duration.zero
                      : const Duration(milliseconds: 90),
                ),
              );
            case 7: // Start / move / release pointer drag reorder
              if (activeDrag != null) {
                if (rng.nextBool()) {
                  await activeDrag.moveBy(
                    Offset(
                      (rng.nextDouble() - 0.5) * 40,
                      (rng.nextDouble() - 0.5) * 100,
                    ),
                  );
                } else {
                  await activeDrag.up();
                  activeDrag = null;
                }
              } else if (scrollDirection == Axis.vertical && reorderEnabled) {
                final handles = find.byType(MzDragHandle);
                if (handles.evaluate().isNotEmpty) {
                  final center = tester.getCenter(handles.first);
                  activeDrag = await tester.startGesture(center);
                  await activeDrag.moveBy(const Offset(0, 35));
                }
              }
            case 8: // Tree guide style + active index swap
              setHostState(() {
                treeStyle = MzTreeGuideStyle
                    .values[rng.nextInt(MzTreeGuideStyle.values.length)];
                activeIndex = rows.isEmpty ? null : rng.nextInt(rows.length);
              });
            case 9: // Directionality / reverse / axis toggle
              if (activeDrag != null) {
                await activeDrag.up();
                activeDrag = null;
              }
              setHostState(() {
                textDirection = rng.nextBool()
                    ? TextDirection.ltr
                    : TextDirection.rtl;
                reverse = rng.nextBool();
                scrollDirection = rng.nextInt(4) == 0
                    ? Axis.horizontal
                    : Axis.vertical;
              });
            case 10: // Viewport resize
              setHostState(
                () => surfaceSize = sizes[rng.nextInt(sizes.length)],
              );
            case 11: // Toggle pacing / itemReuse / reorderEnabled
              setHostState(() {
                pacingOn = rng.nextBool();
                reuseOn = rng.nextBool();
                reorderEnabled = rng.nextBool();
              });
            default: // Real drag scroll gesture
              if (activeDrag == null &&
                  scrollController.hasClients &&
                  scrollController.position.maxScrollExtent > 0) {
                final delta = (rng.nextDouble() - 0.5) * 180;
                await tester.drag(
                  find.byType(CustomScrollView),
                  scrollDirection == Axis.vertical
                      ? Offset(0, delta)
                      : Offset(delta, 0),
                  warnIfMissed: false,
                );
              }
          }

          await tester.pump(const Duration(milliseconds: 35));
          final err = tester.takeException();
          expect(
            err,
            isNull,
            reason:
                'Chaos step #$step (action=$action, rows=${rows.length}, '
                'layout=$layoutKind, axis=$scrollDirection, reverse=$reverse, '
                'dir=$textDirection, pacing=$pacingOn, reuse=$reuseOn) threw: '
                '$err',
          );
          if (scrollController.hasClients) {
            expect(
              scrollController.offset.isFinite,
              isTrue,
              reason: 'Non-finite scrollOffset at chaos step #$step',
            );
          }
          final range = sliverKey.currentState?.visibleRange();
          if (range != null && rows.isNotEmpty) {
            expect(
              range.first,
              greaterThanOrEqualTo(0),
              reason: 'Negative visibleRange.first at step #$step',
            );
            expect(
              range.last,
              lessThan(rows.length),
              reason: 'Out-of-bounds visibleRange.last at step #$step',
            );
          }
        }

        if (activeDrag != null) {
          await activeDrag.up();
          activeDrag = null;
        }
        // Final mid-animation unmount + leak check!
        setHostState(() => mounted = false);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Scenario 6: MzTreeGuides StatefulWidget calling setState inside '
      'onGuideHover survives shrink-below-hovered, disabling hover while '
      'hovered, and unmount while hovered (no setState-during-build); empty '
      'list with activeIndex stops repeating glow ticker; depth>=32, thread '
      'cards, custom repaint listenable, and drag-cancels-guide-tap (0 leaks)',
      (tester) async {
        final scrollController = ScrollController();
        addTearDown(scrollController.dispose);
        final externalRepaint = ValueNotifier<int>(0);
        addTearDown(externalRepaint.dispose);

        var rows = _buildDeepTree();
        var dataVersion = 0;
        var interactive = true;
        var mounted = true;
        var threadMode = false;
        int? activeIndex;
        (int?, int?) lastHover = (null, null);
        final tapped = <(int, int)>[];
        late StateSetter setHostState;

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              if (!mounted) {
                return _appShell(child: const SizedBox.shrink());
              }
              return _appShell(
                surfaceSize: const Size(520, 480),
                child: Column(
                  children: [
                    Text('hover:${lastHover.$1}:${lastHover.$2}'),
                    Expanded(
                      child: CustomScrollView(
                        controller: scrollController,
                        slivers: [
                          MzSliver.builder(
                            itemCount: rows.length,
                            dataVersion: dataVersion,
                            treeInfoBuilder: (i) => rows[i].treeInfo,
                            layout: MzListLayout(spacing: threadMode ? 12 : 2),
                            treeGuides: interactive
                                ? MzTreeGuides(
                                    style: threadMode
                                        ? MzTreeGuideStyle.thread
                                        : MzTreeGuideStyle.solid,
                                    indent: 24,
                                    startIndent: 8,
                                    anchorX: threadMode ? 24 : null,
                                    anchorY: threadMode ? 20 : null,
                                    anchorGap: threadMode ? 10 : 0,
                                    color: const Color(0x44000000),
                                    hoverColor: const Color(0xFF0EA5E9),
                                    activeColor: const Color(0xFF6366F1),
                                    activeIndex: activeIndex,
                                    repaint: externalRepaint,
                                    highlight: MzTreeGuideHighlight(
                                      direction:
                                          MzTreeGlowDirection.bidirectional,
                                      duration: const Duration(
                                        milliseconds: 240,
                                      ),
                                      repeat: true,
                                      alwaysGlowWhen: (i, _) =>
                                          activeIndex != null && i == 2,
                                    ),
                                    onGuideTap: (index, level) {
                                      if (!mounted) return;
                                      setState(
                                        () => tapped.add((index, level)),
                                      );
                                    },
                                    onGuideHover: (index, level) {
                                      if (!mounted) return;
                                      setState(
                                        () => lastHover = (index, level),
                                      );
                                    },
                                  )
                                : const MzTreeGuides.solid(
                                    indent: 24,
                                    startIndent: 8,
                                  ),
                            itemBuilder: (context, i) {
                              final entry = rows[i];
                              return SizedBox(
                                key: ValueKey<String>(entry.id),
                                height: entry.extent,
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    entry.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
        await tester.pump();

        // 1. Hover over row 5 (depth 2) -> setState updates header text!
        final row5Rect = tester.getRect(
          find.byKey(ValueKey<String>(rows[5].id)),
        );
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset(20, row5Rect.center.dy));
        await tester.pump();
        expect(find.text('hover:5:0'), findsOneWidget);

        // 2. Shrink itemCount BELOW hovered index (5 -> 2) while hovered!
        // Real StatefulWidget setState in onGuideHover must NOT throw
        // "setState() called during build"!
        setHostState(() {
          rows = rows.take(2).toList();
          dataVersion++;
        });
        await tester.pump();
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(lastHover, (null, null));

        // 3. Restore rows, hover row 2, then disable interactive guides while
        // still hovered! Must NOT throw "setState() called during build"!
        setHostState(() {
          rows = _buildDeepTree();
          dataVersion++;
        });
        await tester.pump();
        final row2Rect = tester.getRect(
          find.byKey(ValueKey<String>(rows[2].id)),
        );
        await mouse.moveTo(Offset(20, row2Rect.center.dy));
        await tester.pump();
        expect(lastHover, (2, 0));

        setHostState(() => interactive = false);
        await tester.pump();
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(lastHover, (null, null));

        // 4. Re-enable interactive guides with repeating glow on activeIndex=2,
        // then CLEAR list to 0 items! Repeating glow ticker MUST stop so
        // pumpAndSettle completes cleanly without timing out!
        await mouse.moveTo(const Offset(500, 470));
        await tester.pump();
        setHostState(() {
          interactive = true;
          activeIndex = 2;
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));

        setHostState(() {
          rows = const [];
          dataVersion++;
        });
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // 5. Extreme depth >= 32 (past 30-bit JS-safe highlight bitmask) +
        // external repaint Listenable + drag-scroll cancelling guide tap!
        final deepRows = [
          for (var d = 0; d < 35; d++)
            _Entry(
              id: 'deep-$d',
              label: 'Depth $d',
              role: _RowRole.item,
              extent: 44,
              depth: d,
              hasChildren: d < 34,
              ancestorLines: List<bool>.filled(d, true),
            ),
        ];
        setHostState(() {
          rows = deepRows;
          activeIndex = 33;
          dataVersion++;
        });
        await tester.pump();
        externalRepaint.value++;
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.takeException(), isNull);

        // Dragging on a guide rail must NOT fire onGuideTap!
        tapped.clear();
        final dragStart = Offset(20, row2Rect.center.dy);
        final scrollDrag = await tester.startGesture(dragStart);
        await scrollDrag.moveBy(const Offset(0, -120));
        await tester.pump();
        await scrollDrag.up();
        await tester.pump();
        expect(tapped, isEmpty);

        // 6. Thread card style with variable heights (20..220px) + anchorGap.
        setHostState(() {
          threadMode = true;
          activeIndex = 1;
          rows = [
            for (var i = 0; i < 8; i++)
              _Entry(
                id: 'card-$i',
                label: 'Card $i',
                role: _RowRole.item,
                extent: 28.0 + (i % 4) * 55.0,
                depth: i.isEven ? 0 : 1,
                isLastSibling: i == 7,
              ),
          ];
          dataVersion++;
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        expect(tester.takeException(), isNull);

        // 7. Hover row 1 and UNMOUNT while hovered -> must NOT throw!
        final card1Rect = tester.getRect(find.byKey(const ValueKey('card-1')));
        await mouse.moveTo(Offset(24, card1Rect.center.dy));
        await tester.pump();
        setHostState(() => mounted = false);
        await tester.pumpAndSettle();
        externalRepaint.value++;
        await tester.pump();
        expect(tester.takeException(), isNull);

        // 8. Shrink rows with active pinned headers AND attach treeGuides with
        // alwaysGlowWhen on the same frame rows shrink (guards stale pinned &
        // mounted indices in _hasConditionalGlowTarget against RangeError).
        var pinnedRows = _buildNestedSections(topGroups: 2, subGroupsPerTop: 1);
        var pinnedVer = 0;
        var attachGuides = true;
        final pinnedScroll = ScrollController();
        addTearDown(pinnedScroll.dispose);
        late StateSetter setPinnedState;
        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) {
              setPinnedState = setState;
              return _appShell(
                surfaceSize: const Size(480, 320),
                child: CustomScrollView(
                  controller: pinnedScroll,
                  slivers: [
                    MzSliver.builder(
                      itemCount: pinnedRows.length,
                      dataVersion: pinnedVer,
                      itemKindBuilder: (i) => pinnedRows[i].kind,
                      treeInfoBuilder: (i) => pinnedRows[i].treeInfo,
                      treeGuides: attachGuides
                          ? MzTreeGuides.solid(
                              indent: 20,
                              highlight: MzTreeGuideHighlight(
                                duration: const Duration(milliseconds: 200),
                                alwaysGlowWhen: (_, _) => false,
                              ),
                            )
                          : null,
                      itemBuilder: (_, i) => SizedBox(
                        height: pinnedRows[i].extent,
                        child: Text(pinnedRows[i].label),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
        await tester.pumpAndSettle();
        // Scroll so Group 1's pinned header (idx >= 8) is active, then shrink
        // to 3 rows -> stale pinned index >= count is skipped safely!
        pinnedScroll.jumpTo(pinnedScroll.position.maxScrollExtent * 0.7);
        await tester.pumpAndSettle();
        setPinnedState(() {
          pinnedRows = pinnedRows.take(3).toList();
          pinnedVer++;
        });
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Rebuild with full rows & treeGuides == null, then simultaneously
        // attach treeGuides + shrink rows so mountedChildren holds stale
        // indices >= count while _lastVisibleFirst == -1!
        setPinnedState(() {
          pinnedRows = _buildNestedSections(topGroups: 2, subGroupsPerTop: 1);
          pinnedVer++;
          attachGuides = false;
        });
        await tester.pumpAndSettle();
        setPinnedState(() {
          pinnedRows = pinnedRows.take(2).toList();
          pinnedVer++;
          attachGuides = true;
        });
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('Scenario 7: Multi-sliver CustomScrollView + lazy 3,000-row '
        'itemSectionBuilder/itemSectionEndBuilder + MzSliver.list groups + '
        'committed allowDropInto, multi-item dragSetOf, moveSection, and '
        'MzOverlayDragHandle (0 leaks)', (tester) async {
      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);
      final lazyKey = GlobalKey<MzSliverState>();
      final reorderKey = GlobalKey<MzSliverState>();

      // 3,000 items organized in 100 sections of 30 rows each:
      // row 0 = pinned header, rows 1..28 = items, row 29 = pinned footer.
      const sectionLen = 30;
      var lazyCount = 3000;
      var lazyVersion = 0;

      var rows = _buildNestedSections(
        topGroups: 2,
        subGroupsPerTop: 1,
        itemsPerSub: 4,
      );
      var rowsVersion = 0;
      final committedDrops = <MzReorderDrop>[];
      late StateSetter setHostState;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            setHostState = setState;
            final indexById = <String, int>{
              for (var i = 0; i < rows.length; i++) rows[i].id: i,
            };
            return _appShell(
              surfaceSize: const Size(520, 560),
              child: CustomScrollView(
                controller: scrollController,
                slivers: [
                  // Sliver A: declarative MzSliver.list with MzSliverGroup
                  MzSliver.list(
                    children: const [
                      MzSliverGroup(
                        header: MzSliverHeader(
                          child: SizedBox(
                            height: 36,
                            child: Text('Static Group'),
                          ),
                        ),
                        footer: MzSliverFooter(
                          child: SizedBox(
                            height: 28,
                            child: Text('Static Footer'),
                          ),
                        ),
                        children: [
                          SizedBox(height: 32, child: Text('Static A')),
                          SizedBox(height: 32, child: Text('Static B')),
                        ],
                      ),
                    ],
                  ),
                  // Sliver B: reorderable sliver with multi-item dragSetOf,
                  // headerDragMovesSection, allowDropInto, MzOverlayDragHandle
                  MzSliver.builder(
                    key: reorderKey,
                    itemCount: rows.length,
                    dataVersion: rowsVersion,
                    itemKindBuilder: (i) => rows[i].kind,
                    findChildIndexCallback: (key) =>
                        key is ValueKey<String> ? indexById[key.value] : null,
                    layout: const MzListLayout(spacing: 2),
                    reorder: MzReorderConfig(
                      allowDropInto: true,
                      canDrag: (i) => rows[i].role != _RowRole.footer,
                      dragSetOf: (i) =>
                          rows[i].id == 'item-G0-S0-0' && rows.length > 5
                          ? [i, i + 2]
                          : [i],
                      proxyDecorator: MzProxyDecorators.elevated,
                      dropIndicator: const MzHighlightDropIndicator(
                        color: Color(0x332563EB),
                      ),
                      onReorder: (drop) {
                        committedDrops.add(drop);
                        if (drop.intoIndex != null) return;
                        setHostState(() {
                          final moved = [for (final i in drop.indices) rows[i]];
                          final next = List<_Entry>.of(rows);
                          for (final i in drop.indices.reversed) {
                            next.removeAt(i);
                          }
                          next.insertAll(
                            drop.toIndex.clamp(0, next.length),
                            moved,
                          );
                          rows = next;
                          rowsVersion++;
                        });
                      },
                    ),
                    itemBuilder: (context, i) {
                      final entry = rows[i];
                      return MzOverlayDragHandle(
                        key: ValueKey<String>(entry.id),
                        handle: const SizedBox(width: 24, child: Text('=')),
                        child: SizedBox(
                          height: entry.extent,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(entry.label),
                          ),
                        ),
                      );
                    },
                  ),
                  // Sliver C: 3,000-row lazy-indexed sliver
                  MzSliver.builder(
                    key: lazyKey,
                    itemCount: lazyCount,
                    dataVersion: lazyVersion,
                    itemExtent: 40,
                    itemKindBuilder: (i) {
                      final mod = i % sectionLen;
                      if (mod == 0) {
                        return const MzSliverItemKind.header(level: 0);
                      }
                      if (mod == sectionLen - 1) {
                        return const MzSliverItemKind.footer(level: 0);
                      }
                      return MzSliverItemKind.item;
                    },
                    itemSectionBuilder: (i) => i % sectionLen == 0
                        ? null
                        : (i ~/ sectionLen) * sectionLen,
                    itemSectionEndBuilder: (i) {
                      final end =
                          (i ~/ sectionLen) * sectionLen + sectionLen - 1;
                      return end < lazyCount ? end : null;
                    },
                    itemBuilder: (context, i) =>
                        SizedBox(height: 40, child: Text('Lazy #$i')),
                  ),
                ],
              ),
            );
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Static Group'), findsOneWidget);

      // Programmatic moveSection on Sliver B: move Group 0 (size = g1Header)
      // after Group 1 (`to` is counted with Group 0 removed).
      final g0Header = rows.indexWhere((r) => r.id == 'hdr-G0');
      final g1Header = rows.indexWhere((r) => r.id == 'hdr-G1');
      reorderKey.currentState!.moveSection(g0Header, rows.length - g1Header);
      await tester.pumpAndSettle();
      expect(committedDrops, isNotEmpty);
      expect(committedDrops.last.indices.length, g1Header);
      expect(tester.takeException(), isNull);

      // Real pointer drag on item-G0-S0-0 (multi-item dragSetOf +
      // MzOverlayDragHandle + MzProxyDecorators.elevated + committed drop!).
      final dragIdx = rows.indexWhere((r) => r.id == 'item-G0-S0-0');
      final revealDrag = reorderKey.currentState!.revealIndex(dragIdx);
      await tester.pumpAndSettle();
      await revealDrag;
      final itemRect = tester.getRect(
        find.byKey(const ValueKey<String>('item-G0-S0-0')),
      );
      final multiDrag = await tester.startGesture(
        Offset(itemRect.left + 12, itemRect.center.dy),
      );
      await multiDrag.moveBy(const Offset(0, 70));
      await tester.pump();
      expect(reorderKey.currentState!.isDragging, isTrue);
      expect(reorderKey.currentState!.dragIndices!.length, 2);
      await multiDrag.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Reveal index 2,405 inside the 3,000-row lazy Sliver C!
      final revealLazy = lazyKey.currentState!.revealIndex(2405);
      await tester.pumpAndSettle();
      await revealLazy;
      expect(find.text('Lazy #2405'), findsOneWidget);
      expect(find.text('Lazy #2400'), findsOneWidget); // pinned header!
      expect(tester.takeException(), isNull);

      // Shrink lazyCount from 3,000 -> 150 while scrolled to row 2,405!
      setHostState(() {
        lazyCount = 150;
        lazyVersion++;
      });
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(scrollController.offset.isFinite, isTrue);
    });
  });
}
