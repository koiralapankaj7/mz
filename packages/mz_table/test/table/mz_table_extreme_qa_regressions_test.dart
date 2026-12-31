import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/columns/mz_column_menu.dart' show mzPlaceMenu;
import 'package:mz_table/src/columns/mz_column_reordering.dart'
    show mzDropAt, mzStepped;
import 'package:mz_table/src/navigation/mz_cell_moves.dart';
import 'package:mz_table/src/pinning/mz_strip_labels.dart' show mzCollapsedBody;
import 'package:mz_table/src/rendering/render_mz_table_row.dart';

import '../support/edit_harness.dart';
import '../support/table_harness.dart';

const double _headerHeight = 48;

final class _TreeMarks extends ChangeNotifier implements MzCellMarks {
  @override
  Set<Object> get markedColumns => const {'b'};

  @override
  MzCellIcon? iconAt(Object rowKey, Object columnId) =>
      columnId == 'b' ? const MzCellIcon(Icons.chevron_right) : null;

  @override
  MzCellBar? barAt(Object rowKey, Object columnId) => null;

  @override
  Iterable<Object>? get changedRowKeys => null;

  @override
  TextStyle get currentMatchStyle => MzCellMarks.defaultCurrentMatchStyle;

  @override
  bool flashesAt(Object rowKey, Object columnId) => false;

  @override
  MzCellStyle? formatAt(Object rowKey, Object columnId) => null;

  @override
  bool isDirtyAt(Object rowKey, Object columnId) => false;

  @override
  bool isSavingAt(Object rowKey, Object columnId) => false;

  @override
  TextStyle get matchStyle => MzCellMarks.defaultMatchStyle;

  @override
  TextSpan spanOf(String text, List<MzTextMark> marks) => TextSpan(text: text);

  @override
  List<MzTextMark>? textMarksAt(Object rowKey, Object columnId) => null;
}

final class _TreeDelegate extends MzTableDelegate {
  @override
  int get rowCount => 1;

  @override
  Object rowKey(int index) => index;

  @override
  MzTreeNode? treeAt(int index) =>
      const MzTreeNode(depth: 0, hasChildren: true, expanded: false);
}

final class _CollapsedGroupDelegate extends MzTableDelegate {
  @override
  int get rowCount => 1;

  @override
  Object rowKey(int index) => 'g$index';

  @override
  MzTableRowKind rowKindAt(int index) => const MzTableRowKind.group(level: 0);

  @override
  MzTableGroup? groupAt(int index) => const MzTableGroup(
    key: 'g0',
    columnId: 'a',
    value: 'Group 0',
    depth: 0,
    count: 2,
    collapsed: true,
  );
}

final class _PlainDelegate extends MzTableDelegate {
  _PlainDelegate(this.rowCount);

  @override
  final int rowCount;

  @override
  Object rowKey(int index) => 'r$index';
}

void main() {
  group('Wave A — RTL regressions', () {
    testWidgets(
      'RTL-1: painted tree toggle and directional cell icon mirror in RTL',
      (tester) async {
        final marks = _TreeMarks();
        addTearDown(marks.dispose);
        for (final dir in [TextDirection.ltr, TextDirection.rtl]) {
          await tester.pumpWidget(
            Directionality(
              textDirection: dir,
              child: MzTable(
                delegate: _TreeDelegate(),
                columns: [
                  MzColumn(
                    id: 'a',
                    width: const MzColumnWidth.fixed(160),
                    text: (_) => 'Node',
                  ),
                  MzColumn(
                    id: 'b',
                    width: const MzColumnWidth.fixed(160),
                    text: (_) => 'Go',
                  ),
                ],
                tree: MzTableTree(column: 'a', onExpansionChanged: (_) {}),
                cellMarks: marks,
              ),
            ),
          );
          final row = tester.allRenderObjects
              .whereType<RenderMzTableRow>()
              .firstWhere((r) => r.role == MzTableRowRole.data);
          final a = row.windowCells.firstWhere((c) => c.column.id == 'a');
          final b = row.windowCells.firstWhere((c) => c.column.id == 'b');
          expect(a.toggleMirror, dir == TextDirection.rtl);
          expect(b.iconMirror, dir == TextDirection.rtl);
        }
      },
    );

    testWidgets(
      'RTL-2: mzCollapsedBody uses previousPage (not double-flipped) in RTL',
      (tester) async {
        final plan = MzColumnPlan(
          [
            const MzColumn(
              id: 'lead',
              pin: MzColumnPin.leading,
              width: MzColumnWidth.fixed(100),
            ),
            const MzColumn(id: 'body', width: MzColumnWidth.fixed(100)),
          ],
          pinning: const MzTablePinning(
            budget: MzPinBudget(
              minBody: MzPinExtent.pixels(80),
              collapsibleBody: true,
            ),
          ),
        );
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.rtl,
            child: MzTableTheme(
              data: const MzTableThemeData(tokens: MzTableTokens.fallback),
              child: Builder(
                builder: (context) => SizedBox(
                  width: 40,
                  height: 200,
                  child: mzCollapsedBody(
                    context,
                    plan,
                    onRestore: () {},
                    headerExtent: 48,
                    theme: const MzTableThemeData(),
                  ),
                ),
              ),
            ),
          ),
        );
        final icon = tester.widget<Icon>(find.byType(Icon));
        expect(icon.icon, Icons.chevron_left);
      },
    );

    testWidgets(
      'RTL-3: wide autoHeight multiline group band centers inside viewport '
      'in RTL',
      (tester) async {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.rtl,
            child: MzTableTheme(
              data: const MzTableThemeData(
                headerCellTheme: MzTableHeaderCellThemeData(
                  bandLayout: MzBandLayout.spanned,
                ),
              ),
              child: SizedBox(
                width: 320,
                height: 300,
                child: MzTable.builder(
                  rowCount: 1,
                  header: const MzTableHeader(autoHeight: true),
                  columns: [
                    MzColumnGroup(
                      id: 'g',
                      label: 'Wide\nGroup',
                      children: [
                        for (var i = 0; i < 6; i++)
                          MzColumn(
                            id: 'c$i',
                            title: 'Col $i',
                            width: const MzColumnWidth.fixed(160),
                            text: (_) => '$i',
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        final band = tester.allRenderObjects
            .whereType<RenderMzTableRow>()
            .firstWhere((r) => r.role == MzTableRowRole.band);
        final cell = band.windowCells.first;
        expect(cell.laidOut, isNotNull);
        expect(cell.laidOut!.paragraph.boxed, isFalse);
      },
    );

    testWidgets('RTL-4: mzPlaceMenu aligns menu right edge to anchor in RTL', (
      tester,
    ) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.rtl,
          child: SizedBox(
            width: 800,
            height: 400,
            child: mzPlaceMenu(
              const Offset(600, 100),
              const SizedBox(width: 150, height: 80),
            ),
          ),
        ),
      );
      final box = tester.renderObject<RenderBox>(
        find.byWidgetPredicate((w) => w is SizedBox && w.width == 150),
      );
      expect(box.localToGlobal(Offset.zero), const Offset(450, 100));
    });
  });

  group(
    'Wave B & C — Keyboard, editing, clipboard & selection regressions',
    () {
      test(
        'KBD-1: _groupMove Up onto covered columnSpan lands on span start',
        () {
          final grid = MzCellGrid(
            rowCount: 3,
            columnCount: 3,
            pageRows: 5,
            isRow: (r) => r != 1,
            isGroup: (r) => r == 1,
            canFocus: (r, c) => !(r == 0 && c == 2),
            cellStart: (r, c) => r == 0 && c == 2 ? 1 : c,
          );
          final up = mzMoveCell(grid, 1, 2, MzTableMove.up);
          expect(up, isNotNull);
          expect(up!.row, 0);
          expect(up.column, 1);
        },
      );

      testWidgets(
        'KBD-4: focusAfterRows fires on ArrowDown at last row; onCursorPastEnd '
        'fires on collapsed last group row',
        (tester) async {
          final controller = MzTableController();
          addTearDown(controller.dispose);
          var tookFocus = 0;
          var pastEndCount = 0;
          await pumpTable(
            tester,
            MzTable.builder(
              rowCount: 2,
              rowKey: (i) => i,
              controller: controller,
              navigation: MzTableNavigation.cells(
                focusAfterRows: () {
                  tookFocus++;
                  return true;
                },
                onCursorPastEnd: (_) => pastEndCount++,
              ),
              columns: [
                MzColumn(
                  id: 'a',
                  width: const MzColumnWidth.fixed(120),
                  text: (r) => 'r$r',
                ),
              ],
            ),
          );
          final row0 = tester.allRenderObjects
              .whereType<RenderMzTableRow>()
              .firstWhere((r) => r.role == MzTableRowRole.data && r.index == 0);
          await tester.tapAt(row0.localToGlobal(const Offset(40, 15)));
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump();
          expect(tookFocus, 0);
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump();
          expect(tookFocus, 1);
          expect(pastEndCount, 0);

          final groupController = MzTableController();
          addTearDown(groupController.dispose);
          var groupPastEnd = 0;
          await pumpTable(
            tester,
            MzTable(
              delegate: _CollapsedGroupDelegate(),
              grouping: MzTableGrouping(onExpansionChanged: (_) {}),
              controller: groupController,
              navigation: MzTableNavigation.cells(
                onCursorPastEnd: (_) => groupPastEnd++,
              ),
              columns: [
                MzColumn(
                  id: 'a',
                  width: const MzColumnWidth.fixed(120),
                  text: (r) => 'r$r',
                ),
              ],
            ),
          );
          final groupRow = tester.allRenderObjects
              .whereType<RenderMzTableRow>()
              .firstWhere((r) => r.role == MzTableRowRole.group);
          await tester.tapAt(groupRow.localToGlobal(const Offset(40, 15)));
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump();
          expect(groupPastEnd, 1);
        },
      );

      testWidgets(
        'KBD-6 & KBD-7: row mode Enter-typing + Tab and clicking read-only '
        'column both emit MzRowEditEnd',
        (tester) async {
          final controller = MzTableController();
          addTearDown(controller.dispose);
          final rowEnds = <MzRowEditEnd>[];
          await pumpTable(
            tester,
            MzTable.builder(
              rowCount: 2,
              rowKey: (i) => i,
              controller: controller,
              itemExtent: editRowHeight,
              navigation: const MzTableNavigation.cells(),
              editing: MzTableEditing(
                mode: MzEditMode.row,
                onEdit: (e) {
                  if (e is MzRowEditEnd) rowEnds.add(e);
                },
              ),
              columns: [
                MzColumn(
                  id: 'ro',
                  width: const MzColumnWidth.fixed(editColumnWidth),
                  text: (r) => 'ro$r',
                ),
                MzColumn(
                  id: 'a',
                  width: const MzColumnWidth.fixed(editColumnWidth),
                  text: (r) => 'a$r',
                  editor: textEditor,
                ),
                MzColumn(
                  id: 'b',
                  width: const MzColumnWidth.fixed(editColumnWidth),
                  text: (r) => 'b$r',
                  editor: textEditor,
                ),
              ],
            ),
          );
          await tester.tapAt(
            const Offset(editColumnWidth * 1.5, _headerHeight + 16),
          );
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
          await tester.pump();
          expect(controller.cursor.value?.active, isTrue);
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pump();
          expect(controller.cursor.value?.active, isFalse);
          expect(rowEnds, hasLength(1));

          await tester.tapAt(
            const Offset(editColumnWidth * 1.5, _headerHeight + 16),
          );
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pump();
          expect(controller.cursor.value?.active, isTrue);
          await tester.tapAt(
            const Offset(editColumnWidth * 0.5, _headerHeight + 16),
          );
          await tester.pump();
          expect(controller.cursor.value?.active, isFalse);
          expect(rowEnds, hasLength(2));
        },
      );

      testWidgets(
        'KBD-9: tapping outside invalid text editor keeps focus so Escape '
        'cancels',
        (tester) async {
          final controller = MzTableController();
          addTearDown(controller.dispose);
          await pumpTable(
            tester,
            MzTable.builder(
              rowCount: 2,
              rowKey: (i) => i,
              controller: controller,
              itemExtent: editRowHeight,
              navigation: const MzTableNavigation.cells(),
              editing: MzTableEditing(
                validate: (_, _, v) => v == 'bad' ? 'Invalid' : null,
                onEdit: (_) {},
              ),
              columns: [
                MzColumn(
                  id: 'a',
                  width: const MzColumnWidth.fixed(editColumnWidth),
                  text: (r) => 'ok$r',
                  editor: textEditor,
                ),
              ],
            ),
          );
          await tester.tapAt(const Offset(40, _headerHeight + 16));
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pump();
          await tester.enterText(find.byType(EditableText), 'bad');
          await tester.pump();
          await tester.tapAt(const Offset(40, 16));
          await tester.pump();
          expect(controller.cursor.value?.active, isTrue);
          expect(controller.draft.error, 'Invalid');
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pump();
          expect(controller.cursor.value?.active, isFalse);
        },
      );

      testWidgets(
        'KBD-14: Ctrl+A respects MzTableSelection.cells(range: false)',
        (tester) async {
          final controller = MzTableController();
          addTearDown(controller.dispose);
          await pumpTable(
            tester,
            MzTable.builder(
              rowCount: 3,
              rowKey: (i) => i,
              controller: controller,
              itemExtent: editRowHeight,
              navigation: const MzTableNavigation.cells(),
              selection: const MzTableSelection.cells(range: false),
              columns: [
                MzColumn(
                  id: 'a',
                  width: const MzColumnWidth.fixed(100),
                  text: (r) => 'a$r',
                ),
                MzColumn(
                  id: 'b',
                  width: const MzColumnWidth.fixed(100),
                  text: (r) => 'b$r',
                ),
              ],
            ),
          );
          await tester.tapAt(const Offset(40, _headerHeight + 16));
          await tester.pump();
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          await tester.pump();
          expect(controller.range.ranges.length, lessThanOrEqualTo(1));
          if (controller.range.ranges.isNotEmpty) {
            final r = controller.range.ranges.first;
            expect(r.anchorRow, r.focusRow);
            expect(r.anchorColumn, r.focusColumn);
          }
        },
        variant: TargetPlatformVariant.only(TargetPlatform.linux),
      );
    },
  );

  group('Wave D — Fill handle, reorder, spanRows & hover regressions', () {
    testWidgets(
      'D-1.1 & D-1.2: fill handle hides while editor open; Escape cancels '
      'fill drag',
      (tester) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        final fills = <MzCellFill>[];
        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: 4,
            rowKey: (i) => i,
            controller: controller,
            itemExtent: editRowHeight,
            navigation: const MzTableNavigation.cells(),
            selection: const MzTableSelection.cells(),
            editing: MzTableEditing(onFill: fills.add, onEdit: (_) {}),
            columns: [
              MzColumn(
                id: 'a',
                width: const MzColumnWidth.fixed(editColumnWidth),
                text: (r) => 'a$r',
                editor: textEditor,
              ),
            ],
          ),
        );
        final row0 = tester.allRenderObjects
            .whereType<RenderMzTableRow>()
            .firstWhere((r) => r.role == MzTableRowRole.data && r.index == 0);
        await tester.tapAt(row0.localToGlobal(const Offset(40, 15)));
        await tester.pump();
        const corner = Offset(editColumnWidth - 2, editRowHeight - 2);
        expect(row0.onFillHandle(corner), isTrue);

        final globalCorner = row0.localToGlobal(corner);
        final g = await tester.startGesture(globalCorner);
        await tester.pump();
        await g.moveTo(globalCorner + const Offset(0, editRowHeight * 2));
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        await g.up();
        await tester.pump();
        expect(fills, isEmpty);

        await tester.tapAt(const Offset(40, _headerHeight + 16));
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(controller.cursor.value?.active, isTrue);
        expect(row0.onFillHandle(corner), isFalse);
      },
    );

    test('D-3.1 & D-3.2: column reorder keeps collapsed group intact and uses '
        'resolved PinBudget region', () {
      final gColumns = <MzColumnNode>[
        const MzColumn(id: 'a', width: MzColumnWidth.fixed(100)),
        const MzColumnGroup(
          id: 'g',
          label: 'G',
          collapsible: true,
          expanded: false,
          children: [
            MzColumn(id: 'g1', width: MzColumnWidth.fixed(100)),
            MzColumn(
              id: 'g2',
              groupShow: MzColumnGroupShow.open,
              width: MzColumnWidth.fixed(100),
            ),
          ],
        ),
        const MzColumn(id: 'b', width: MzColumnWidth.fixed(100)),
      ];
      final gPlan = MzColumnPlan(gColumns);
      final gSol = gPlan.solve(500);
      final gShown = gPlan.displayLeavesAt(500);
      final stepped = mzStepped(
        gPlan,
        gSol,
        gShown,
        gPlan.columnById('a')!,
        MzColumnReorderBehavior.sameSection,
        towardsStart: false,
      );
      expect(stepped, isNotNull);
      expect(stepped!.$1, ['g1', 'g2', 'a', 'b']);

      final pColumns = <MzColumnNode>[
        const MzColumn(
          id: 'l1',
          pin: MzColumnPin.leading,
          width: MzColumnWidth.fixed(100),
        ),
        const MzColumn(
          id: 'l2',
          pin: MzColumnPin.leading,
          width: MzColumnWidth.fixed(100),
        ),
        const MzColumn(
          id: 't1',
          pin: MzColumnPin.trailing,
          width: MzColumnWidth.fixed(100),
        ),
      ];
      final pPlan = MzColumnPlan(
        pColumns,
        pinning: const MzTablePinning(
          budget: MzPinBudget(
            minBody: MzPinExtent.pixels(100),
            maxLeading: MzPinExtent.pixels(100),
          ),
        ),
      );
      final pSol = pPlan.solve(300);
      final pShown = pPlan.displayLeavesAt(300);
      expect(pSol.regionOf('l2'), MzColumnPin.none);
      final moved = mzDropAt(
        pPlan,
        pSol,
        pShown,
        pPlan.columnById('t1')!,
        -80,
        MzColumnReorderBehavior.all,
      );
      expect(moved, isNotNull);
      expect(moved!.$2, MzColumnPin.none);
    });

    test(
      'D-4.2: expanding an MzRowDetails panel breaks spanRows vertical merge',
      () {
        final col = MzColumn(id: 'dept', spanRows: true, value: (_) => 'Eng');
        final delegate = _PlainDelegate(2);
        final plan = MzColumnPlan([col]);
        final closed = MzCellGeometry.maybeOf(
          null,
          delegate,
          plan,
          expandedDetails: const {},
        )!;
        expect(closed.mergesUp(1, col), isTrue);

        final open = MzCellGeometry.maybeOf(
          null,
          delegate,
          plan,
          expandedDetails: const {'r0'},
        )!;
        expect(open.mergesUp(1, col), isFalse);
      },
    );

    testWidgets(
      'D-4.3: shrinking rows clears stale hover and notifies onCellHover(null)',
      (tester) async {
        final hovered = <MzTableVicinity?>[];
        var count = 3;
        late StateSetter rebuild;
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MzTable.builder(
                rowCount: count,
                rowKey: (i) => 'r$i',
                itemExtent: editRowHeight,
                gestures: MzTableGestures(onCellHover: hovered.add),
                columns: [
                  MzColumn(
                    id: 'a',
                    width: const MzColumnWidth.fixed(120),
                    text: (r) => 'r$r',
                  ),
                ],
              );
            },
          ),
        );
        final row2 = tester.allRenderObjects
            .whereType<RenderMzTableRow>()
            .firstWhere((r) => r.role == MzTableRowRole.data && r.index == 2);
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);
        await tester.pump();
        await mouse.moveTo(row2.localToGlobal(const Offset(40, 15)));
        await tester.pump();
        expect(hovered.last?.row, 2);
        rebuild(() => count = 1);
        await tester.pump();
        expect(hovered.last, isNull);
      },
    );
  });
}
