// Consolidated tests for rendering/mz_table_node_test.dart.

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart' show MzSliver;
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/rendering/mz_table_node.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';

import '../support/table_harness.dart';

// ---- core (mz_table_node_test.dart) ----
// The table's one sliver (rendering/mz_table_node.dart, §2.16,
// §2.17 and §2.19 of the design): its table node of rows of cells, its
// sideways scroll actions, and its overlay layer: the box over its visible
// part (as tall as the table shows, painted over it, hit first, and a hit
// on none of its children goes on to the rows) and the tooltip anchor over
// the cell of its tip, placed as it lays out. The tooltips themselves are
// test/cells/mz_cell_tooltips_test.dart's.

Widget _table({ScrollController? vertical, MzTableNavigation? navigation}) =>
    Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 400,
        height: 120,
        child: MzTable.builder(
          rowCount: 40,
          columns: [
            MzColumn(
              id: 'a',
              width: const MzColumnWidth.fixed(100),
              text: (i) => 'a$i',
              tooltip: (i) => 'tip $i',
            ),
          ],
          itemExtent: 30,
          verticalDetails: vertical == null
              ? const ScrollableDetails.vertical()
              : ScrollableDetails.vertical(controller: vertical),
          tooltips: const MzCellTooltips(),
          navigation: navigation,
        ),
      ),
    );

RenderMzTableNode _overlay(WidgetTester tester) =>
    tester.renderObject(find.byType(MzTableNode));

/// The tooltip anchor: the overlay's box under the tip's `RawTooltip`.
RenderBox? _anchor(WidgetTester tester) {
  final tip = find.bySubtype<RawTooltip>();
  return tip.evaluate().isEmpty ? null : tester.renderObject<RenderBox>(tip);
}

/// The mouse rests on the row at [index] for its tooltip's wait.
Future<TestGesture> _hoverRow(WidgetTester tester, int index) async {
  final row = rowsOf(
    tester,
    role: MzTableRowRole.data,
  ).firstWhere((r) => r.index == index);
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  addTearDown(mouse.removePointer);
  await mouse.addPointer(location: const Offset(390, 0));
  await mouse.moveTo(row.localToGlobal(const Offset(50, 15)));
  await tester.pump();
  // The anchor comes once the mouse has rested for the wait.
  await tester.pump(const MzCellTooltips().waitDuration);
  return mouse;
}

/// The table's node: the first with the table role.
SemanticsNode _tableNode(WidgetTester tester) {
  SemanticsNode? found;
  bool visit(SemanticsNode node) {
    if (node.role == SemanticsRole.table) {
      found = node;
      return false;
    }
    node.visitChildren(visit);
    return found == null;
  }

  visit(
    tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!,
  );
  return found!;
}

// ---- cost (mz_table_node_cost_test.dart) ----
// With semantics on, a rebuild of a wide table must not do work per pair
// of columns: the cells' hints name each column's place on screen, and
// finding the places compared every column with every other (1.2 s of
// flushSemantics at 2000 columns, with the same 837 nodes). The legacy
// test/legacy/core/mz_table_semantics_cost_test.dart rebuilt the table
// for a new sort; the header's sort waits for sorting (stage 2), so here
// the parent rebuilds the table with the same columns.

/// Counts the column comparisons the table makes.
int _compares = 0;

class _Column extends MzColumn {
  const _Column(String id)
    : super(
        id: id,
        width: const MzColumnWidth.fixed(100),
        headerBuilder: _header,
        cellBuilder: _cell,
      );

  static Widget _header(BuildContext context) => const Text('h');
  static Widget _cell(BuildContext context, MzTableVicinity cell) =>
      Text('${cell.row}');

  @override
  // ignore: hash_and_equals, the count only
  bool operator ==(Object other) {
    _compares++;
    return super == other;
  }
}

Future<int> _comparesPerRebuild(WidgetTester tester, int columns) async {
  final shown = [for (var c = 0; c < columns; c++) _Column('c$c')];
  Widget table() => MaterialApp(
    home: Material(
      child: MzTable.builder(
        rowCount: 100,
        rowKey: (i) => i,
        indexOfRowKey: (key) => key as int,
        key: ValueKey(columns),
        columns: shown,
      ),
    ),
  );
  await tester.pumpWidget(table());
  await tester.pumpAndSettle();
  _compares = 0;
  // Each pump is a new table widget with a new delegate, as a sort makes.
  for (var i = 0; i < 4; i++) {
    await tester.pumpWidget(table());
  }
  return _compares ~/ 4;
}

void main() {
  group('core', () {
    testWidgets('a table of rows of cells, header cells as column headers', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpApp(
        tester,
        MzTable.builder(rowCount: 3, columns: testColumns(more: 1)),
      );
      final table = _tableNode(tester);
      final rows = <SemanticsNode>[];
      table.visitChildren((node) {
        rows.add(node);
        return true;
      });
      expect(rows, isNotEmpty);
      expect(rows.every((row) => row.role == SemanticsRole.row), isTrue);
      final cells = <(SemanticsRole, String)>[];
      for (final row in rows) {
        row.visitChildren((cell) {
          cells.add((cell.role, cell.label));
          return true;
        });
      }
      expect(cells, contains((SemanticsRole.columnHeader, 'Name')));
      expect(cells, contains((SemanticsRole.cell, 'Name 1')));
      semantics.dispose();
    });

    testWidgets('scroll actions scroll the columns', (tester) async {
      final semantics = tester.ensureSemantics();
      final horizontal = ScrollController();
      addTearDown(horizontal.dispose);
      await pumpApp(
        tester,
        MzTable.builder(
          rowCount: 3,
          columns: testColumns(more: 20),
          horizontalDetails: ScrollableDetails.horizontal(
            controller: horizontal,
          ),
        ),
      );
      final table = _tableNode(tester);
      expect(
        table.getSemanticsData().hasAction(SemanticsAction.scrollLeft),
        isTrue,
      );
      tester.binding.renderViews.first.owner!.semanticsOwner!.performAction(
        table.id,
        SemanticsAction.scrollLeft,
      );
      await tester.pump();
      expect(horizontal.offset, greaterThan(0));
      semantics.dispose();
    });

    testWidgets('a footer total says which column it is of', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpApp(
        tester,
        MzTable.builder(
          rowCount: 3,
          columns: [
            const MzColumn(id: 'name', title: 'Name', text: nameOf),
            MzColumn(
              id: 'n',
              title: 'Amount',
              value: (i) => i,
              aggregate: MzAggregate.sum,
            ),
          ],
          footer: const MzTableFooter.totals(totals: {'n': 3}),
        ),
      );
      final cells = <(String, String)>[];
      _tableNode(tester).visitChildren((row) {
        row.visitChildren((cell) {
          cells.add((cell.label, cell.hint));
          return true;
        });
        return true;
      });
      expect(cells, contains(('3', 'Amount')));
      expect(cells, contains(('Total', '')));
      semantics.dispose();
    });

    group('the box over the visible part', () {
      testWidgets("the box covers the sliver's painted part", (tester) async {
        final box = GlobalKey();
        var taps = 0;
        final scroll = ScrollController();
        addTearDown(scroll.dispose);
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: CustomScrollView(
              controller: scroll,
              slivers: [
                const SliverToBoxAdapter(child: SizedBox(height: 100)),
                MzTableNode(
                  sliver: SliverToBoxAdapter(
                    child: GestureDetector(
                      onTap: () => taps++,
                      child: Container(height: 2000, color: Colors.blue),
                    ),
                  ),
                  overlay: SizedBox.expand(key: box),
                ),
              ],
            ),
          ),
        );
        final rect = tester.getRect(find.byKey(box));
        // 600 high view, the sliver from 100 down.
        expect(rect, const Rect.fromLTWH(0, 100, 800, 500));
        await tester.tapAt(const Offset(400, 300));
        expect(taps, 1, reason: 'the empty box lets the hit through');

        scroll.jumpTo(300);
        await tester.pump();
        expect(
          tester.getRect(find.byKey(box)),
          const Rect.fromLTWH(0, 0, 800, 600),
        );
      });

      testWidgets('focusing a node in the box scrolls nothing', (tester) async {
        final node = FocusNode();
        addTearDown(node.dispose);
        final scroll = ScrollController();
        addTearDown(scroll.dispose);
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: CustomScrollView(
              controller: scroll,
              slivers: [
                MzTableNode(
                  sliver: const SliverToBoxAdapter(
                    child: SizedBox(height: 3000),
                  ),
                  overlay: Focus(
                    focusNode: node,
                    child: const SizedBox.expand(),
                  ),
                ),
              ],
            ),
          ),
        );
        scroll.jumpTo(1000);
        await tester.pump();
        node.requestFocus();
        await tester.pumpAndSettle();
        expect(scroll.offset, 1000);
      });
    });

    group('the tooltip anchor', () {
      testWidgets("the overlay's geometry is its sliver's; no anchor without a "
          'tip', (tester) async {
        await pumpApp(tester, _table());
        final overlay = _overlay(tester);
        late RenderSliver sliver;
        overlay.visitChildren((child) {
          if (child is RenderSliver) sliver = child;
        });
        expect(overlay.geometry!.scrollExtent, sliver.geometry!.scrollExtent);
        expect(overlay.geometry!.paintExtent, sliver.geometry!.paintExtent);
        expect(_anchor(tester), isNull);
      });

      testWidgets('the anchor covers its cell and follows it down', (
        tester,
      ) async {
        final vertical = ScrollController();
        addTearDown(vertical.dispose);
        await pumpApp(tester, _table(vertical: vertical));
        final mouse = await _hoverRow(tester, 1);
        final anchor = _anchor(tester)!;
        expect(anchor.size, const Size(100, 30));
        // The mouse leaves the table, as a row under a resting mouse is
        // entered when a scroll brings it there (as MouseRegion is): the
        // anchor follows its tip's cell, not the mouse.
        await mouse.moveTo(const Offset(390, 300));
        await tester.pump();
        final at = anchor.localToGlobal(Offset.zero);
        vertical.jumpTo(20);
        await tester.pump();
        expect(anchor.localToGlobal(Offset.zero), at - const Offset(0, 20));
        // Scrolled out past the cache extent: an empty anchor.
        vertical.jumpTo(vertical.position.maxScrollExtent);
        await tester.pump();
        expect(anchor.size, Size.zero);
      });

      testWidgets('a hit reaches the anchor, then the rows under it', (
        tester,
      ) async {
        await pumpApp(tester, _table());
        await _hoverRow(tester, 1);
        final anchor = _anchor(tester)!;
        final hits = tester.hitTestOnBinding(
          anchor.localToGlobal(const Offset(50, 15)),
        );
        final targets = hits.path.map((e) => e.target).toList();
        final row = targets.indexWhere((t) => t is RenderMzTableRow);
        final box = targets.indexOf(anchor);
        expect(box, isNonNegative);
        expect(row, greaterThan(box));
        expect((targets[row] as RenderMzTableRow).index, 1);
      });

      testWidgets('the anchor says nothing to screen readers of its own', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await pumpApp(tester, _table());
        await _hoverRow(tester, 1);
        expect(
          find.semantics.byPredicate((node) => node.tooltip == 'tip 1'),
          findsNothing,
        );
        handle.dispose();
      });
    });

    group('the keys box and the tooltip anchor in one layer', () {
      testWidgets('a hit on the anchor reaches the rows through the keys '
          'box, and the box covers the visible part', (tester) async {
        await pumpApp(
          tester,
          _table(navigation: const MzTableNavigation.rows()),
        );
        expect(find.byType(MzTableNode), findsOneWidget);
        // The keys box: the table's shortcuts, the overlay's own child.
        final keys = find
            .descendant(
              of: find.byType(MzTableNode),
              matching: find.byType(Shortcuts),
            )
            .first;
        expect(
          tester.renderObject<RenderBox>(keys).parent,
          isA<RenderMzTableNode>(),
        );
        expect(tester.getSize(keys), const Size(400, 120));
        await _hoverRow(tester, 1);
        final anchor = _anchor(tester)!;
        expect(anchor.size, const Size(100, 30));
        final hits = tester.hitTestOnBinding(
          anchor.localToGlobal(const Offset(50, 15)),
        );
        final targets = hits.path.map((e) => e.target).toList();
        final row = targets.indexWhere((t) => t is RenderMzTableRow);
        expect(targets.indexOf(anchor), isNonNegative);
        expect(row, greaterThan(targets.indexOf(anchor)));
        expect((targets[row] as RenderMzTableRow).index, 1);
      });
    });
  });
  group('cost', () {
    testWidgets('a rebuild compares columns in proportion to the columns, not '
        'their square', (tester) async {
      tester.view.physicalSize = const Size(1500, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final handle = tester.ensureSemantics();
      final counts = {
        for (final columns in [100, 250, 2000])
          columns: await _comparesPerRebuild(tester, columns),
      };
      handle.dispose();
      for (final MapEntry(key: columns, value: compares) in counts.entries) {
        expect(
          compares,
          lessThanOrEqualTo(4 * columns),
          reason: 'column comparisons per rebuild: $counts',
        );
      }
    });

    testWidgets(
      'assembleSemanticsNode preserves wrapped non-row child rect across '
      'subsequent semantics updates and cleans up on dispose',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final relabel = ChangeNotifier();
        addTearDown(relabel.dispose);
        var labelText = 'Table v1';
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: CustomScrollView(
              slivers: [
                MzTableNode(
                  label: () => labelText,
                  relabel: relabel,
                  sliver: const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.only(top: 50),
                      child: SizedBox(height: 40, child: Text('Detail body')),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
        final nodeBefore = find.semantics
            .byLabel('Detail body')
            .evaluate()
            .single;
        final rectBefore = nodeBefore.parent!.rect;
        expect(rectBefore.top, greaterThanOrEqualTo(50));

        // Trigger a second semantics assembly via relabel; child transform must
        // not have been zeroed out on the first pass.
        labelText = 'Table v2';
        relabel.notifyListeners();
        await tester.pump();
        final nodeAfter = find.semantics
            .byLabel('Detail body')
            .evaluate()
            .single;
        expect(nodeAfter.parent!.rect, rectBefore);

        // Unmounting disposes RenderMzTableNode and clears _wrappers cleanly.
        await tester.pumpWidget(const SizedBox());
        semantics.dispose();
      },
    );

    testWidgets(
      'foregroundBuilder paints and updates over pinned and scrolling headers',
      (tester) async {
        final scroll = ScrollController();
        addTearDown(scroll.dispose);
        var pinned = true;
        late StateSetter rebuild;
        await pumpApp(
          tester,
          SizedBox(
            width: 300,
            height: 200,
            child: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return MzTable.builder(
                  rowCount: 20,
                  rowKey: (i) => i,
                  itemExtent: 30,
                  verticalDetails: ScrollableDetails.vertical(
                    controller: scroll,
                  ),
                  header: MzTableHeader(pinned: pinned),
                  foregroundBuilder: (_) => const IgnorePointer(
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: SizedBox(
                        key: ValueKey('fg'),
                        width: 40,
                        height: 40,
                      ),
                    ),
                  ),
                  columns: [
                    MzColumn(
                      id: 'a',
                      width: const MzColumnWidth.fixed(150),
                      text: (i) => 'r$i',
                    ),
                  ],
                );
              },
            ),
          ),
        );
        expect(find.byKey(const ValueKey('fg')), findsOneWidget);
        final fgBox = tester.renderObject(find.byKey(const ValueKey('fg')));
        final fg = MzTableForeground.maybeOf(fgBox)!;
        expect(fg.leadingRows, 0);
        expect(fg.rowY(0, 0), isA<double>());
        expect(fg.rowY(2, 60), isA<double>());
        scroll.jumpTo(90);
        await tester.pump();
        rebuild(() => pinned = false);
        await tester.pump();
        scroll.jumpTo(120);
        await tester.pump();
        expect(fg.rowY(0, 0), isA<double>());
        expect(tester.takeException(), isNull);
      },
    );

    for (final pinned in [true, false]) {
      testWidgets('what lies over the rows follows them in every view height, '
          '${pinned ? 'pinned' : 'scrolling'} header', (tester) async {
        final scroll = ScrollController();
        addTearDown(scroll.dispose);
        const foreground = ValueKey('fg');
        Widget table(double height) => SizedBox(
          width: 300,
          height: height,
          child: MzTable.builder(
            rowCount: 40,
            itemExtent: 30,
            verticalDetails: ScrollableDetails.vertical(controller: scroll),
            header: MzTableHeader(pinned: pinned),
            footer: MzTableFooter(cellBuilder: (_, _) => const Text('sum')),
            pinning: const MzTablePinning(
              leadingRowCount: 2,
              trailingRowCount: 1,
            ),
            foregroundBuilder: (_) =>
                const IgnorePointer(child: SizedBox.expand(key: foreground)),
            columns: [
              MzColumn(
                id: 'a',
                width: const MzColumnWidth.fixed(150),
                text: (i) => 'r$i',
              ),
            ],
          ),
        );
        var released = false;
        for (var height = 40.0; height <= 260; height += 20) {
          await pumpApp(tester, table(height));
          for (final offset in [0.0, 25.0, 130.0, 500.0, double.infinity]) {
            scroll.jumpTo(math.min(offset, scroll.position.maxScrollExtent));
            await tester.pump();
            final reason = '$height px at ${scroll.offset}';
            final view = tester.getRect(find.byType(MzTable));
            final rows = {
              for (final row
                  in tester.allRenderObjects.whereType<RenderMzTableRow>())
                if (row.role == .data)
                  row.index: row.localToGlobal(Offset.zero) & row.size,
            };
            double shownEnd(bool Function(int row) of) => [
              view.top,
              for (final MapEntry(:key, :value) in rows.entries)
                if (of(key)) value.bottom.clamp(view.top, view.bottom),
            ].reduce(math.max);
            final head = shownEnd((row) => row < 2);
            released |= pinned && head == view.top;

            final box = tester.renderObject<RenderBox>(find.byKey(foreground));
            final top = box.localToGlobal(Offset.zero).dy;
            expect(top, moreOrLessEquals(head), reason: reason);
            final over = MzTableForeground.maybeOf(box)!;
            for (final MapEntry(key: row, value: at) in rows.entries) {
              if (row == 39 || !at.overlaps(view)) continue;
              expect(
                top + over.rowY(row, row * 30),
                moreOrLessEquals(at.top),
                reason: '$reason, row $row',
              );
            }
          }
        }
        expect(released, pinned, reason: 'a view is too small to pin it');
      });
    }

    testWidgets('the footer stays below the group row while the table comes '
        'into view, and the layer over the rows with it', (tester) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      const foreground = ValueKey('fg');
      await pumpApp(
        tester,
        SizedBox(
          width: 300,
          height: 420,
          child: CustomScrollView(
            controller: scroll,
            slivers: [
              const SliverToBoxAdapter(child: SizedBox(height: 300)),
              MzSliverTable(
                delegate: MzTableBuilderDelegate(
                  rowCount: 41,
                  rowKindAt: (i) => i == 0
                      ? const MzTableRowKind.group(level: 0)
                      : MzTableRowKind.row,
                  groupRowOf: (i) => i == 0 ? null : 0,
                  groupAt: (i) => i > 0
                      ? null
                      : const MzTableGroup(
                          key: 'g',
                          columnId: 'a',
                          value: 'g',
                          depth: 0,
                          count: 40,
                          collapsed: false,
                        ),
                ),
                itemExtent: 48,
                header: const MzTableHeader(height: 48),
                footer: MzTableFooter(
                  height: 48,
                  cellBuilder: (_, _) => const Text('sum'),
                ),
                grouping: const MzTableGrouping(),
                foregroundBuilder: (_) => const IgnorePointer(
                  child: SizedBox.expand(key: foreground),
                ),
                columns: [
                  MzColumn(
                    id: 'a',
                    width: const MzColumnWidth.fixed(150),
                    text: (i) => 'r$i',
                  ),
                ],
              ),
            ],
          ),
        ),
      );
      Rect rowOf(bool Function(RenderMzTableRow row) test) {
        final row = tester.allRenderObjects
            .whereType<RenderMzTableRow>()
            .firstWhere(test);
        return row.localToGlobal(Offset.zero) & row.size;
      }

      for (var offset = 0.0; offset <= 320; offset++) {
        scroll.jumpTo(offset);
        await tester.pump();
        final start = math.max<double>(0, 300 - offset);
        final group = rowOf((row) => row.role == .group);
        expect(group.top, start + 48, reason: '$offset');
        final footer = rowOf((row) => row.role == .footer);
        expect(footer.top, math.max(group.bottom, 372), reason: '$offset');
        final layer = tester.getRect(find.byKey(foreground));
        expect(layer.top, start + 48, reason: '$offset');
      }
    });

    testWidgets('the text of merged rows shows in a view too small to pin the '
        'header, and stays between the rows that pin', (tester) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      for (final (height, top, bottom) in [
        // Neither the header of 48 nor the footer of 40 pins, then the footer
        // alone, the header alone, and both.
        (40.0, 0.0, 40.0),
        (48.0, 0.0, 8.0),
        (60.0, 48.0, 60.0),
        (200.0, 48.0, 160.0),
      ]) {
        await pumpApp(
          tester,
          SizedBox(
            width: 300,
            height: height,
            child: MzTable.builder(
              rowCount: 40,
              itemExtent: 30,
              verticalDetails: ScrollableDetails.vertical(controller: scroll),
              header: const MzTableHeader(height: 48),
              footer: MzTableFooter(
                height: 40,
                cellBuilder: (_, _) => const SizedBox(),
              ),
              mergedCells: MzMergedCells(mergesDown: (_, _) => true),
              columns: [
                MzColumn(
                  id: 'a',
                  width: const MzColumnWidth.fixed(150),
                  text: (i) => 'merged',
                ),
              ],
            ),
          ),
        );
        scroll.jumpTo(500);
        await tester.pump();
        final canvas = TestRecordingCanvas();
        tester
            .renderObject<RenderMzTableNode>(find.byType(MzTableNode))
            .paint(TestRecordingPaintingContext(canvas), Offset.zero);
        final clips = [
          for (final call in canvas.invocations)
            if (call.invocation.memberName == #clipRect)
              call.invocation.positionalArguments.first as Rect,
        ];
        expect(
          clips.where((clip) => clip.width == 150),
          contains(Rect.fromLTRB(0, top, 150, bottom)),
          reason: '$height px',
        );
      }
    });

    testWidgets(
      'MzTableNode handles horizontal/reversed scroll views, null sliver, '
      'pan-zoom, focused changes, and scrollRight semantics',
      (tester) async {
        final semantics = tester.ensureSemantics();
        // Horizontal forward, horizontal reversed, and vertical reversed views.
        for (final (axis, reverse) in [
          (Axis.horizontal, false),
          (Axis.horizontal, true),
          (Axis.vertical, true),
        ]) {
          await tester.pumpWidget(
            Directionality(
              textDirection: TextDirection.ltr,
              child: CustomScrollView(
                scrollDirection: axis,
                reverse: reverse,
                slivers: const [
                  MzTableNode(
                    sliver: SliverToBoxAdapter(
                      child: SizedBox(width: 200, height: 200),
                    ),
                    overlay: SizedBox.expand(),
                    foreground: SizedBox.expand(),
                  ),
                ],
              ),
            ),
          );
          expect(tester.takeException(), isNull);
        }

        // Null sliver lays out as SliverGeometry.zero; scrollRight, panZoom,
        // and focused closure change work cleanly.
        final emptyNode = RenderMzTableNode(
          const MzTableNode(sliver: SliverToBoxAdapter()),
          TextDirection.ltr,
        );
        addTearDown(emptyNode.dispose);
        emptyNode.layout(
          const SliverConstraints(
            axisDirection: AxisDirection.down,
            growthDirection: GrowthDirection.forward,
            userScrollDirection: ScrollDirection.idle,
            scrollOffset: 0,
            precedingScrollExtent: 0,
            overlap: 0,
            remainingPaintExtent: 200,
            crossAxisExtent: 200,
            crossAxisDirection: AxisDirection.right,
            viewportMainAxisExtent: 200,
            remainingCacheExtent: 200,
            cacheOrigin: 0,
          ),
        );
        expect(emptyNode.geometry, SliverGeometry.zero);

        var focusedFlag = false;
        var panZooms = 0;
        final scrolled = <SemanticsAction>[];
        late StateSetter rebuild;
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return CustomScrollView(
                  slivers: [
                    MzTableNode(
                      label: () => 'Node',
                      focused: () => focusedFlag,
                      onFocus: () {},
                      scrollActions: const {SemanticsAction.scrollRight},
                      onScroll: scrolled.add,
                      onPointerPanZoomStart: (_) => panZooms++,
                      sliver: const SliverToBoxAdapter(
                        child: SizedBox(height: 120),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
        final nodes = tester.renderObjectList<RenderMzTableNode>(
          find.byType(MzTableNode),
        );
        final active = nodes.last;
        expect(active.scrollActions, {SemanticsAction.scrollRight});
        final semNode = active.debugSemantics!;
        semNode.owner!.performAction(semNode.id, SemanticsAction.scrollRight);
        expect(scrolled, [SemanticsAction.scrollRight]);
        active.handleEvent(
          const PointerPanZoomStartEvent(position: Offset(10, 10)),
          SliverHitTestEntry(
            active,
            mainAxisPosition: 10,
            crossAxisPosition: 10,
          ),
        );
        expect(panZooms, 1);
        rebuild(() => focusedFlag = true);
        await tester.pump();
        semantics.dispose();
      },
    );

    testWidgets(
      'reverse CustomScrollView exercises AxisDirection.up main-axis position',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 300,
                height: 300,
                child: CustomScrollView(
                  reverse: true,
                  slivers: [
                    MzSliverTable.builder(
                      rowCount: 5,
                      rowKey: (i) => i,
                      itemExtent: 36,
                      columns: [
                        MzColumn(
                          id: 'a',
                          width: const MzColumnWidth.fixed(140),
                          text: (i) => 'r$i',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final node = tester.renderObject<RenderMzTableNode>(
          find.byType(MzTableNode),
        );
        expect(node.geometry?.paintExtent, greaterThan(0));
        expect(tester.takeException(), isNull);

        // Duplicate rowKey in a reverse CustomScrollView visits higher row
        // index before lower row index -> reports ordered (a, b) FlutterError.
        final errors = <FlutterErrorDetails>[];
        final prevError = FlutterError.onError;
        FlutterError.onError = errors.add;
        try {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: 300,
                  height: 300,
                  child: CustomScrollView(
                    reverse: true,
                    slivers: [
                      MzSliverTable.builder(
                        rowCount: 2,
                        rowKey: (_) => 'dup',
                        itemExtent: 36,
                        columns: [
                          MzColumn(
                            id: 'a',
                            width: const MzColumnWidth.fixed(140),
                            text: (i) => 'r$i',
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
        } finally {
          FlutterError.onError = prevError;
        }
        expect(
          errors.any(
            (e) => e.exceptionAsString().contains('share the row key'),
          ),
          isTrue,
        );

        // Updating MzTableNode with a new relabel listenable swaps listeners.
        final n1 = ValueNotifier<int>(0);
        final n2 = ValueNotifier<int>(0);
        addTearDown(n1.dispose);
        addTearDown(n2.dispose);
        Widget buildNode(Listenable relabel) => Directionality(
          textDirection: TextDirection.ltr,
          child: CustomScrollView(
            slivers: [
              MzTableNode(
                sliver: const SliverToBoxAdapter(child: SizedBox(height: 20)),
                relabel: relabel,
              ),
            ],
          ),
        );
        await tester.pumpWidget(buildNode(n1));
        await tester.pumpWidget(buildNode(n2));
        n2.value++;
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'RenderMzTableNode.update binds _previewChanged to plan.preview so '
      'same-layout drag updates only mark paint and detach leaks nothing',
      (tester) async {
        final previewA = ValueNotifier<MzColumnPreview?>(
          const MzColumnPreview(draggedId: 'a'),
        );
        final previewB = ValueNotifier<MzColumnPreview?>(
          const MzColumnPreview(draggedId: 'a'),
        );
        addTearDown(() {
          previewA.dispose();
          previewB.dispose();
        });
        final cols = [
          MzColumn(
            id: 'a',
            width: const MzColumnWidth.fixed(100),
            text: (i) => 'a$i',
          ),
          MzColumn(
            id: 'b',
            width: const MzColumnWidth.fixed(100),
            text: (i) => 'b$i',
          ),
        ];
        final planA = MzColumnPlan.previewed(cols, preview: previewA);
        final planB = MzColumnPlan.previewed(cols, preview: previewB);

        Widget buildNode(MzColumnPlan plan) => Directionality(
          textDirection: TextDirection.ltr,
          child: CustomScrollView(
            slivers: [
              MzTableNode(
                plan: plan,
                sliver: const SliverToBoxAdapter(child: SizedBox(height: 40)),
              ),
            ],
          ),
        );

        await tester.pumpWidget(buildNode(planA));
        await tester.pumpWidget(buildNode(planB));

        final node = tester.renderObject<RenderMzTableNode>(
          find.byType(MzTableNode),
        );
        expect(node.debugNeedsLayout, isFalse);
        expect(node.debugNeedsPaint, isFalse);

        // Old preview listener was removed on update (no leak).
        previewA.value = const MzColumnPreview(
          draggedId: 'a',
          dropTarget: (columnId: 'b', after: true, pin: MzColumnPin.none),
        );
        expect(node.debugNeedsLayout, isFalse);
        expect(node.debugNeedsPaint, isFalse);

        // Same-layout drag preview change on new plan marks paint ONLY.
        previewB.value = const MzColumnPreview(
          draggedId: 'a',
          dropTarget: (columnId: 'b', after: true, pin: MzColumnPin.none),
        );
        expect(node.debugNeedsLayout, isFalse);
        expect(node.debugNeedsPaint, isTrue);
        await tester.pump();

        // Detach cleanly removes _previewChanged from previewB.
        await tester.pumpWidget(const SizedBox.shrink());
        previewB.value = const MzColumnPreview(draggedId: 'b');
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '_paintRowSpans shifts horizontal clip rect by row dx when row is '
      'horizontally translated during row swipe',
      (tester) async {
        await pumpApp(
          tester,
          MzTableTheme(
            data: const MzTableThemeData(
              cellTheme: MzTableCellThemeData(
                rowSpanAlignment: MzRowSpanAlignment.center,
              ),
            ),
            child: MzTable.builder(
              rowCount: 4,
              rowKey: (i) => i,
              itemExtent: 40,
              rowSwiping: MzRowSwiping(
                start: [MzSwipeAction(label: 'Pin', onPressed: (_) {})],
                end: [MzSwipeAction(label: 'Del', onPressed: (_) {})],
              ),
              columns: [
                MzColumn(
                  id: 'pin',
                  title: 'Pin',
                  width: const MzColumnWidth.fixed(80),
                  pin: MzColumnPin.leading,
                  text: (i) => 'P$i',
                ),
                MzColumn(
                  id: 'span',
                  title: 'Span',
                  width: const MzColumnWidth.fixed(120),
                  spanRows: true,
                  text: (_) => 'MERGED',
                ),
                MzColumn(
                  id: 'tail',
                  title: 'Tail',
                  width: const MzColumnWidth.fixed(100),
                  spanRows: true,
                  text: (_) => 'RIGHT_SPAN',
                ),
              ],
            ),
          ),
          size: const Size(300, 240),
        );

        Future<void> swipeRow0(double totalDx) async {
          final drag = await tester.startGesture(
            tester.getRect(dataRow(0)).center,
          );
          for (var step = 0; step < 10; step++) {
            await drag.moveBy(Offset(totalDx / 10, 0));
            await tester.pump(const Duration(milliseconds: 50));
          }
          await drag.up();
          await tester.pumpAndSettle();
        }

        List<Rect> nodeClips() {
          final clips = <Rect>[];
          expect(
            find.byType(MzTableNode),
            paints..everything((method, args) {
              if (method == #clipRect && args[0] is Rect) {
                clips.add(args[0] as Rect);
              }
              return true;
            }),
          );
          return clips;
        }

        final node = tester.renderObject<RenderMzTableNode>(
          find.byType(MzTableNode),
        );

        // 1. Swipe right (dx > 0): 'tail' [200, 300] shifts to [dx+200, dx+300]
        // and must NOT be truncated at unshifted hc.right == 300.
        await swipeRow0(120);
        final rightDx = MatrixUtils.transformPoint(
          renderRow(tester, dataRow(0)).getTransformTo(node),
          Offset.zero,
        ).dx;
        expect(rightDx, greaterThan(0));
        final rightClips = nodeClips();
        expect(
          rightClips.any(
            (r) =>
                (r.left - (rightDx + 200.0)).abs() < 0.01 &&
                (r.right - (rightDx + 300.0)).abs() < 0.01,
          ),
          isTrue,
          reason:
              'expected tail clip [${rightDx + 200}, ${rightDx + 300}], '
              'saw $rightClips',
        );

        // 2. Swipe left (dx < 0): 'span' [80, 200] shifts to [dx+80, dx+200]
        // and must NOT be truncated on the left at unshifted hc.left == 80.
        await swipeRow0(-240);
        final leftDx = MatrixUtils.transformPoint(
          renderRow(tester, dataRow(0)).getTransformTo(node),
          Offset.zero,
        ).dx;
        expect(leftDx, lessThan(0));
        final leftClips = nodeClips();
        expect(
          leftClips.any(
            (r) =>
                (r.left - (leftDx + 80.0)).abs() < 0.01 &&
                (r.right - (leftDx + 200.0)).abs() < 0.01,
          ),
          isTrue,
          reason:
              'expected span clip [${leftDx + 80}, ${leftDx + 200}], '
              'saw $leftClips',
        );
      },
    );

    testWidgets(
      'parked rows under MzMountPacing(progressiveMounting: true) do not '
      'leak ghost merged spans, skew bodyViewport, or match mzDataRowWhere',
      (tester) async {
        var region = 'Region A — Old Parked Long Label';
        var batch = 0;
        var rowCount = 4;
        late StateSetter rebuild;

        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MzTableTheme(
                data: const MzTableThemeData(
                  cellTheme: MzTableCellThemeData(
                    rowSpanAlignment: MzRowSpanAlignment.sticky,
                  ),
                ),
                child: MzTable.builder(
                  dataVersion: batch,
                  rowCount: rowCount,
                  rowKey: (i) => 'b$batch-r$i',
                  itemExtent: 40,
                  performance: const MzTablePerformance(
                    pacing: MzMountPacing(
                      progressiveMounting: true,
                      chunkedMountBudget: 4,
                    ),
                  ),
                  pinning: const MzTablePinning(leadingRowCount: 1),
                  tooltips: const MzCellTooltips(),
                  columns: [
                    MzColumn(
                      id: 'region',
                      title: 'Region',
                      width: const MzColumnWidth.fixed(260),
                      spanRows: true,
                      text: (i) => i == 0 ? 'PIN-$batch' : region,
                      tooltip: (i) => 'tip-$batch-$i',
                    ),
                    MzColumn(
                      id: 'name',
                      title: 'Name',
                      width: const MzColumnWidth.fixed(100),
                      text: (i) => 'R$batch-$i',
                    ),
                  ],
                ),
              );
            },
          ),
          size: const Size(360, 240),
        );

        List<double> spanParagraphWidths() {
          final widths = <double>[];
          expect(
            find.byType(MzTableNode),
            paints..everything((method, args) {
              if (method == #drawParagraph && args[0] is ui.Paragraph) {
                widths.add((args[0] as ui.Paragraph).maxIntrinsicWidth);
              }
              return true;
            }),
          );
          return widths;
        }

        final oldWidths = spanParagraphWidths();
        expect(oldWidths.where((w) => w > 200), hasLength(1));

        // Hover row 1 to activate RenderMzTipSlot before swapping data.
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: const Offset(350, 0));
        await mouse.moveTo(
          renderRow(tester, dataRow(1)).localToGlobal(const Offset(50, 20)),
        );
        await tester.pump();
        await tester.pump(const MzCellTooltips().waitDuration);

        // Replace all rows with brand-new keys and short "B" label so
        // the old "Region A" rows are parked in RenderMzSliver._parked.
        rebuild(() {
          region = 'B';
          batch = 1;
          rowCount = 4;
        });
        await tester.pump();
        expect(tester.takeException(), isNull);

        final node = _overlay(tester);
        final sliver = tester.renderObject<RenderSliver>(find.byType(MzSliver));

        // Confirm old batch-0 rows ARE genuinely parked in RenderMzSliver
        // while batch-1 rows are live (so this exercises the parked-skip path).
        var parkedBatch0 = 0;
        void countParked(RenderObject n) {
          if (n is RenderMzTableRow &&
              n.role == MzTableRowRole.data &&
              '${n.rowKey}'.startsWith('b0-')) {
            parkedBatch0++;
          } else {
            n.visitChildren(countParked);
          }
        }

        sliver.visitChildren(countParked);
        expect(parkedBatch0, greaterThan(0));

        // Verify RenderMzTableNode paints ZERO ghost "Region A" paragraphs
        // (> 200 px) while painting the new short "B" merged span (< 25 px).
        final newWidths = spanParagraphWidths();
        expect(newWidths.where((w) => w > 200), isEmpty);
        expect(newWidths.where((w) => w < 25), hasLength(1));

        // mzDataRowWhere must return ONLY live batch-1 rows, never parked
        // batch-0 rows.
        for (var i = 0; i < 4; i++) {
          final found = mzDataRowWhere(sliver, (r) => r.index == i);
          expect(found, isNotNull);
          expect(found!.rowKey, 'b1-r$i');
        }

        // bodyViewport for non-pinned data row 1 excludes header (48px) +
        // leading pinned row 0 (40px), spans to paintExtent (48 + 4*40 = 208),
        // and is unaffected by parked rows.
        final body = node.bodyViewport(rowIndex: 1)!;
        expect(body.top, moreOrLessEquals(88, epsilon: 1));
        expect(body.bottom, moreOrLessEquals(208, epsilon: 1));

        // Let progressive unmount finish cleanly.
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'kept-alive offstage rows are skipped by mzDataRowWhere, bodyViewport, '
      'and _paintRowSpans',
      (tester) async {
        final scroll = ScrollController();
        addTearDown(scroll.dispose);

        await pumpTable(
          tester,
          MzTableTheme(
            data: const MzTableThemeData(
              cellTheme: MzTableCellThemeData(
                rowSpanAlignment: MzRowSpanAlignment.sticky,
              ),
            ),
            child: MzTable.builder(
              rowCount: 30,
              rowKey: (i) => 'row-$i',
              itemExtent: 40,
              verticalDetails: ScrollableDetails.vertical(controller: scroll),
              tooltips: const MzCellTooltips(),
              columns: [
                MzColumn(
                  id: 'keep',
                  title: 'Keep',
                  width: const MzColumnWidth.fixed(80),
                  cellBuilder: (_, v) => _KeepAliveCell(label: 'k${v.row}'),
                ),
                MzColumn(
                  id: 'span',
                  title: 'Span',
                  width: const MzColumnWidth.fixed(220),
                  spanRows: true,
                  text: (i) =>
                      i < 4 ? 'OFFSTAGE KEPT ALIVE LONG REGION A' : 'REG',
                  tooltip: (i) => 'tip-$i',
                ),
              ],
            ),
          ),
          size: const Size(300, 200),
        );

        // Scroll far past rows 0..3 so AutomaticKeepAlive moves them into
        // RenderMzSliver._keptAlive offstage while rows 15..18 are visible.
        scroll.jumpTo(600);
        await tester.pumpAndSettle();

        final sliver = tester.renderObject<RenderSliver>(find.byType(MzSliver));

        // Confirm row 0 IS still attached in the render tree (kept alive
        // offstage) so this test genuinely exercises the keptAlive skip path.
        var attachedRow0 = 0;
        void countAll(RenderObject n) {
          if (n is RenderMzTableRow &&
              n.role == MzTableRowRole.data &&
              n.index == 0) {
            attachedRow0++;
          } else {
            n.visitChildren(countAll);
          }
        }

        sliver.visitChildren(countAll);
        expect(attachedRow0, 1);

        // mzDataRowWhere must skip offstage kept-alive row 0 and find live
        // visible row 16.
        expect(mzDataRowWhere(sliver, (r) => r.index == 0), isNull);
        final row16 = mzDataRowWhere(sliver, (r) => r.index == 16);
        expect(row16, isNotNull);
        expect(row16!.rowKey, 'row-16');

        // _paintRowSpans must paint ZERO offstage kept-alive long 'Region A'
        // span paragraphs (> 200 px) while painting the visible 'REG' span.
        final widths = <double>[];
        expect(
          find.byType(MzTableNode),
          paints..everything((method, args) {
            if (method == #drawParagraph && args[0] is ui.Paragraph) {
              widths.add((args[0] as ui.Paragraph).maxIntrinsicWidth);
            }
            return true;
          }),
        );
        expect(widths.where((w) => w > 200), isEmpty);
        expect(widths.where((w) => w > 0 && w < 80), isNotEmpty);
      },
    );
  });
}

class _KeepAliveCell extends StatefulWidget {
  const _KeepAliveCell({required this.label});

  final String label;

  @override
  State<_KeepAliveCell> createState() => _KeepAliveCellState();
}

class _KeepAliveCellState extends State<_KeepAliveCell>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Text(widget.label);
  }
}
