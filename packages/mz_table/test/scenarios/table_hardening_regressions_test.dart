// Regression tests for enterprise QA hardening fixes across mz_table:
// column reorder/resize, theme overshoot lerp, non-uniform borders,
// controller post-dispose guards, interactive tooltips, cell saving marks,
// custom editor host & IME composition, navigation & clipboard edge cases,
// overlay scrollbar hit priority, row swiping, span merging, filter IME &
// NaN-safe set filters, and column menu / header fold invariants.

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/columns/mz_column_reordering.dart';
import 'package:mz_table/src/columns/mz_column_resizing.dart';
import 'package:mz_table/src/filtering/mz_typed_filter_box.dart';
import 'package:mz_table/src/filtering/mz_value_checklist.dart';
import 'package:mz_table/src/navigation/mz_cell_moves.dart';
import 'package:mz_table/src/navigation/mz_table_keys.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart';

import '../support/edit_harness.dart';
import '../support/table_harness.dart';

class _SimpleMarks extends MzCellMarks with ChangeNotifier {
  Set<(Object, Object)> saving = {};

  @override
  Set<Object> get markedColumns => {for (final (_, col) in saving) col};

  @override
  bool isSavingAt(Object rowKey, Object columnId) =>
      saving.contains((rowKey, columnId));
}

Widget _textEditor(
  BuildContext context,
  MzTableVicinity cell,
  MzEditDraft draft,
) => MzCellTextEditor(cell: cell, draft: draft);

void main() {
  group('P0-1: column reorder mid-drag removal', () {
    test('mzMovedOrder returns unchanged order when anchor is missing', () {
      expect(mzMovedOrder(const ['a', 'b', 'c'], 'a', before: 'gone'), [
        'a',
        'b',
        'c',
      ]);
      expect(mzMovedOrder(const ['a', 'b', 'c'], 'a', after: 'gone'), [
        'a',
        'b',
        'c',
      ]);
    });

    testWidgets(
      'removing target column mid-drag completes cleanly without RangeError',
      (tester) async {
        late StateSetter rebuild;
        var dropTarget = false;
        final events = <MzColumnReorderEvent>[];

        await pumpApp(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MzTable.builder(
                rowCount: 3,
                rowKey: (i) => i,
                columns: [
                  MzColumn(
                    id: 'a',
                    title: 'A',
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => 'a$i',
                  ),
                  if (!dropTarget)
                    MzColumn(
                      id: 'b',
                      title: 'B',
                      width: const MzColumnWidth.fixed(100),
                      text: (i) => 'b$i',
                    ),
                  MzColumn(
                    id: 'c',
                    title: 'C',
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => 'c$i',
                  ),
                ],
                columnReordering: MzColumnReordering(
                  displaceColumns: false,
                  onReorder: events.add,
                ),
              );
            },
          ),
        );

        final aCenter = tester.getCenter(find.text('A'));
        final bCenter = tester.getCenter(find.text('B'));
        final drag = await tester.startGesture(
          aCenter,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await drag.moveTo(bCenter + const Offset(20, 0));
        await tester.pump();
        rebuild(() => dropTarget = true);
        await tester.pump();
        await drag.up();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('P0-2: column resize arena rejection recovery', () {
    testWidgets(
      'vertical touch scroll rejecting resize zone does not brick resizes',
      (tester) async {
        final widths = <Object, double>{'a': 120, 'b': 120};
        late StateSetter rebuild;

        await pumpApp(
          tester,
          SizedBox(
            width: 400,
            height: 200,
            child: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return MzTable.builder(
                  rowCount: 40,
                  rowKey: (i) => i,
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: MzColumnWidth.resizable(widths['a']!),
                      text: (i) => 'a$i',
                    ),
                    MzColumn(
                      id: 'b',
                      title: 'B',
                      width: MzColumnWidth.resizable(widths['b']!),
                      text: (i) => 'b$i',
                    ),
                  ],
                  columnResizing: MzColumnResizing(
                    onResize: (e) {
                      if (e is MzColumnResizeEnd) {
                        rebuild(() => widths.addAll(e.widths));
                      }
                    },
                  ),
                );
              },
            ),
          ),
        );

        final tableTopLeft = tester.getTopLeft(find.byType(MzTable));
        final handle = tableTopLeft + const Offset(120, 20);
        final touch = await tester.startGesture(handle);
        await touch.moveBy(const Offset(0, -60));
        await tester.pump();
        await touch.up();
        await tester.pumpAndSettle();

        final mouse = await tester.startGesture(handle);
        await mouse.moveBy(const Offset(40, 0));
        await tester.pump();
        await mouse.up();
        await tester.pumpAndSettle();

        expect(widths['a'], greaterThan(120));
      },
    );
  });

  group('P0-3: theme & cell style overshoot lerp safety', () {
    test(
      'lerp with overshoot t (< 0 and > 1) never asserts or goes negative',
      () {
        const a = MzTableThemeData(
          cellStyle: MzCellStyle(padding: EdgeInsets.all(2)),
          cellTheme: MzTableCellThemeData(
            savingThickness: 1,
            savingSize: 6,
            editableCellInset: EdgeInsets.all(1),
          ),
          headerCellTheme: MzTableHeaderCellThemeData(
            labelPadding: EdgeInsets.all(2),
          ),
          toggleTheme: MzTableToggleThemeData(labelPadding: EdgeInsets.all(2)),
        );
        const b = MzTableThemeData(
          cellStyle: MzCellStyle(padding: EdgeInsets.all(12)),
          cellTheme: MzTableCellThemeData(
            savingThickness: 5,
            savingSize: 20,
            editableCellInset: EdgeInsets.all(8),
          ),
          headerCellTheme: MzTableHeaderCellThemeData(
            labelPadding: EdgeInsets.all(12),
          ),
          toggleTheme: MzTableToggleThemeData(labelPadding: EdgeInsets.all(12)),
        );

        for (final t in [-0.35, -1.0, 1.35, 2.0]) {
          final lerped = a.lerp(b, t);
          expect(lerped.cellTheme.savingThickness, greaterThanOrEqualTo(0));
          expect(lerped.cellTheme.savingSize, greaterThanOrEqualTo(0));
          expect(
            lerped.cellStyle!.padding!.resolve(TextDirection.ltr).left,
            greaterThanOrEqualTo(0),
          );
          expect(
            lerped.cellTheme.editableCellInset!.resolve(TextDirection.ltr).left,
            greaterThanOrEqualTo(0),
          );
          expect(
            lerped.headerCellTheme.labelPadding!
                .resolve(TextDirection.ltr)
                .left,
            greaterThanOrEqualTo(0),
          );
          expect(
            lerped.toggleTheme.labelPadding!.resolve(TextDirection.ltr).left,
            greaterThanOrEqualTo(0),
          );
        }
      },
    );

    testWidgets('MzAnimatedTableTheme survives Curves.easeInBack overshoot', (
      tester,
    ) async {
      late StateSetter rebuild;
      var compact = false;

      await pumpApp(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return MzAnimatedTableTheme(
              curve: Curves.easeInBack,
              data: MzTableThemeData(
                cellStyle: MzCellStyle(
                  padding: EdgeInsets.all(compact ? 0 : 12),
                ),
                cellTheme: MzTableCellThemeData(
                  savingThickness: compact ? 0.5 : 4,
                  savingSize: compact ? 4 : 18,
                  editableCellInset: EdgeInsets.all(compact ? 0 : 6),
                ),
              ),
              child: MzTable.builder(
                rowCount: 3,
                rowKey: (i) => i,
                columns: [
                  MzColumn(
                    id: 'a',
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => 'a$i',
                  ),
                ],
              ),
            );
          },
        ),
      );

      rebuild(() => compact = true);
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('P0-4: non-uniform border with borderRadius', () {
    testWidgets(
      'mzCellStyleFromInputDecoration (default UnderlineInputBorder) and '
      'non-uniform row/cell borders with borderRadius paint without asserting',
      (tester) async {
        await pumpApp(
          tester,
          Builder(
            builder: (context) {
              final inputStyle = mzCellStyleFromInputDecoration(context);
              return MzTableTheme(
                data: MzTableThemeData(
                  rowDecoration: const WidgetStatePropertyAll(
                    MzRowDecoration(
                      border: Border(bottom: BorderSide()),
                      borderRadius: BorderRadius.all(Radius.circular(6)),
                    ),
                  ),
                  cellTheme: MzTableCellThemeData(
                    editableCellStyle: inputStyle,
                  ),
                ),
                child: MzTable.builder(
                  rowCount: 2,
                  rowKey: (i) => i,
                  editing: const MzTableEditing(),
                  columns: [
                    MzColumn(
                      id: 'a',
                      width: const MzColumnWidth.fixed(120),
                      text: (i) => 'a$i',
                      editor: _textEditor,
                    ),
                    MzColumn(
                      id: 'b',
                      width: const MzColumnWidth.fixed(120),
                      text: (i) => 'b$i',
                      cellStyle: const MzCellStyle(
                        border: WidgetStatePropertyAll(
                          Border(
                            top: BorderSide(color: Color(0xffff0000)),
                            bottom: BorderSide(color: Color(0xff0000ff)),
                          ),
                        ),
                        borderRadius: BorderRadius.all(Radius.circular(8)),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('P1-1: MzTableController post-dispose safety', () {
    test(
      'double dispose is idempotent and post-dispose getters guard leaks',
      () {
        final controller = MzTableController()..dispose();
        expect(controller.dispose, returnsNormally);
        expect(() => controller.range, throwsStateError);
        expect(() => controller.draft, throwsStateError);
        expect(() => controller.filterDraftOf('a'), throwsStateError);
        expect(controller.endEdit(), isTrue);
        expect(() => controller.revealCell(0, 'a'), returnsNormally);
        expect(controller.toString(), contains('disposed'));
      },
    );
  });

  group('P1-2: interactive cell tooltips lifecycle', () {
    testWidgets(
      'hovering into interactive popover then closing does not wedge tips open',
      (tester) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);

        await pumpApp(
          tester,
          MzTable.builder(
            controller: controller,
            rowCount: 3,
            rowKey: (i) => i,
            navigation: const MzTableNavigation.cells(),
            editing: const MzTableEditing(),
            tooltips: MzCellTooltips(
              interactive: true,
              waitDuration: Duration.zero,
              exitDuration: const Duration(milliseconds: 100),
              builder: (context, details) => Container(
                key: ValueKey('tip-${details.row}'),
                padding: const EdgeInsets.all(8),
                color: const Color(0xffffffff),
                child: Text('Tip ${details.row}'),
              ),
            ),
            columns: [
              MzColumn(
                id: 'a',
                width: const MzColumnWidth.fixed(120),
                text: (i) => 'a$i',
                noteOf: (i) => 'note $i',
                editor: _textEditor,
              ),
            ],
          ),
        );

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);

        await mouse.moveTo(cellCenterOf(tester, 0, 'a'));
        await tester.pump();
        expect(find.byKey(const ValueKey('tip-0')), findsOneWidget);

        await mouse.moveTo(
          tester.getCenter(find.byKey(const ValueKey('tip-0'))),
        );
        await tester.pump();

        controller.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 'a',
          active: true,
        );
        await tester.pump();
        expect(find.byKey(const ValueKey('tip-0')), findsNothing);

        controller.endEdit(cancel: true);
        await tester.pump();
        await mouse.moveTo(cellCenterOf(tester, 1, 'a'));
        await tester.pump();
        expect(find.byKey(const ValueKey('tip-1')), findsOneWidget);

        await mouse.moveTo(const Offset(750, 550));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.byKey(const ValueKey('tip-1')), findsNothing);
      },
    );

    testWidgets(
      'sweeping over non-tooltip cells does not reset exit grace timer forever',
      (tester) async {
        await pumpApp(
          tester,
          MzTable.builder(
            rowCount: 5,
            rowKey: (i) => i,
            tooltips: MzCellTooltips(
              interactive: true,
              waitDuration: Duration.zero,
              exitDuration: const Duration(milliseconds: 100),
              builder: (context, details) => Text('Tip ${details.row}'),
            ),
            columns: [
              MzColumn(
                id: 'a',
                width: const MzColumnWidth.fixed(120),
                text: (i) => 'a$i',
                noteOf: (i) => i == 0 ? 'only row 0' : null,
              ),
            ],
          ),
        );

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);

        await mouse.moveTo(cellCenterOf(tester, 0, 'a'));
        await tester.pump();
        expect(find.text('Tip 0'), findsOneWidget);

        await mouse.moveTo(cellCenterOf(tester, 1, 'a'));
        await tester.pump(const Duration(milliseconds: 60));
        await mouse.moveTo(cellCenterOf(tester, 2, 'a'));
        await tester.pump(const Duration(milliseconds: 60));
        await mouse.moveTo(cellCenterOf(tester, 3, 'a'));
        await tester.pump(const Duration(milliseconds: 20));
        expect(find.text('Tip 0'), findsNothing);
      },
    );

    testWidgets(
      'tooltip hides when its data row scrolls behind pinned header',
      (tester) async {
        final vScroll = ScrollController();
        addTearDown(vScroll.dispose);

        await pumpApp(
          tester,
          SizedBox(
            width: 300,
            height: 200,
            child: MzTable.builder(
              verticalDetails: ScrollableDetails.vertical(controller: vScroll),
              rowCount: 30,
              rowKey: (i) => i,
              tooltips: MzCellTooltips(
                interactive: true,
                waitDuration: Duration.zero,
                exitDuration: const Duration(seconds: 5),
                builder: (context, details) => Text('Tip ${details.row}'),
              ),
              columns: [
                MzColumn(
                  id: 'a',
                  title: 'A',
                  width: const MzColumnWidth.fixed(150),
                  text: (i) => 'a$i',
                  noteOf: (i) => 'note $i',
                ),
              ],
            ),
          ),
        );

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);

        await mouse.moveTo(cellCenterOf(tester, 0, 'a'));
        await tester.pump();
        expect(find.text('Tip 0'), findsOneWidget);

        vScroll.jumpTo(56);
        await tester.pump();
        expect(find.text('Tip 0'), findsNothing);
      },
    );

    testWidgets(
      'interactive tooltip with exitDuration zero scrolled behind pinned '
      'header while hovered does not throw during build/layout',
      (tester) async {
        final vScroll = ScrollController();
        addTearDown(vScroll.dispose);

        await pumpApp(
          tester,
          SizedBox(
            width: 300,
            height: 200,
            child: MzTable.builder(
              verticalDetails: ScrollableDetails.vertical(controller: vScroll),
              rowCount: 30,
              rowKey: (i) => i,
              tooltips: MzCellTooltips(
                interactive: true,
                waitDuration: Duration.zero,
                exitDuration: Duration.zero,
                builder: (context, details) => Container(
                  key: ValueKey('zero-tip-${details.row}'),
                  padding: const EdgeInsets.all(8),
                  color: const Color(0xffffffff),
                  child: Text('ZeroTip ${details.row}'),
                ),
              ),
              columns: [
                MzColumn(
                  id: 'a',
                  title: 'A',
                  width: const MzColumnWidth.fixed(150),
                  text: (i) => 'a$i',
                  noteOf: (i) => 'note $i',
                ),
              ],
            ),
          ),
        );

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);

        await mouse.moveTo(cellCenterOf(tester, 0, 'a'));
        await tester.pump();
        expect(find.byKey(const ValueKey('zero-tip-0')), findsOneWidget);

        // Hover directly onto the interactive popover (_hovered = true).
        await mouse.moveTo(
          tester.getCenter(find.byKey(const ValueKey('zero-tip-0'))),
        );
        await tester.pump();

        // Scroll row 0 behind pinned header (visible: true -> false).
        vScroll.jumpTo(56);
        await tester.pump();
        await tester.pump(Duration.zero);
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('zero-tip-0')), findsNothing);
      },
    );

    testWidgets(
      'unmounting interactive popover on content clear resets hover state '
      'and table unmount while hovered leaks nothing',
      (tester) async {
        late StateSetter rebuild;
        var hasError = true;
        var exitDuration = Duration.zero;
        var mountedTable = true;

        await pumpApp(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              if (!mountedTable) return const SizedBox.shrink();
              return MzTable.builder(
                rowCount: 3,
                rowKey: (i) => i,
                editing: MzTableEditing(
                  errors: hasError
                      ? const {
                          0: {'a': MzValidation.error('Bad')},
                        }
                      : const {},
                ),
                tooltips: MzCellTooltips(
                  interactive: true,
                  waitDuration: Duration.zero,
                  exitDuration: exitDuration,
                  builder: (context, details) => details.message == null
                      ? null
                      : Container(
                          key: ValueKey('err-tip-${details.row}'),
                          padding: const EdgeInsets.all(8),
                          color: const Color(0xffffffff),
                          child: Text(details.message!),
                        ),
                ),
                columns: [
                  MzColumn(
                    id: 'a',
                    width: const MzColumnWidth.fixed(120),
                    text: (i) => 'a$i',
                    noteOf: (i) => i == 1 ? 'note 1' : null,
                  ),
                ],
              );
            },
          ),
        );

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);

        await mouse.moveTo(cellCenterOf(tester, 0, 'a'));
        await tester.pump();
        expect(find.byKey(const ValueKey('err-tip-0')), findsOneWidget);

        await mouse.moveTo(
          tester.getCenter(find.byKey(const ValueKey('err-tip-0'))),
        );
        await tester.pump();

        // Clear error while pointer is hovering popover with Duration.zero
        // exitDuration -> popover disposes during build/layout without throw.
        rebuild(() => hasError = false);
        await tester.pump();
        await tester.pump(Duration.zero);
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('err-tip-0')), findsNothing);

        // Switch to non-zero exitDuration, hover row 1 and verify normal
        // dismiss works (hover state was not wedged by unmount).
        rebuild(() => exitDuration = const Duration(milliseconds: 80));
        await tester.pump();
        await mouse.moveTo(cellCenterOf(tester, 1, 'a'));
        await tester.pump();
        expect(find.byKey(const ValueKey('err-tip-1')), findsOneWidget);

        await mouse.moveTo(const Offset(750, 550));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byKey(const ValueKey('err-tip-1')), findsNothing);

        // Hover row 1 popover again, then unmount the entire table cleanly.
        await mouse.moveTo(cellCenterOf(tester, 1, 'a'));
        await tester.pump();
        await mouse.moveTo(
          tester.getCenter(find.byKey(const ValueKey('err-tip-1'))),
        );
        await tester.pump();
        rebuild(() => mountedTable = false);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('P1-3: cell saving marks lifecycle', () {
    testWidgets(
      'swapping cellMarks to idle, deleting saving row, and offscreen sliver '
      'pause ticker',
      (tester) async {
        final marksA = _SimpleMarks()..saving = {(0, 'a')};
        final marksIdle = _SimpleMarks();
        addTearDown(marksA.dispose);
        addTearDown(marksIdle.dispose);

        late StateSetter rebuild;
        var active = marksA;
        var rows = [0, 1, 2];

        await pumpApp(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MzTable.builder(
                rowCount: rows.length,
                rowKey: (i) => rows[i],
                cellMarks: active,
                columns: [
                  MzColumn(
                    id: 'a',
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => 'r${rows[i]}',
                  ),
                ],
              );
            },
          ),
        );
        expect(tester.binding.hasScheduledFrame, isTrue);

        rebuild(() => active = marksIdle);
        await tester.pumpAndSettle();
        expect(tester.binding.hasScheduledFrame, isFalse);

        rebuild(() => active = marksA);
        await tester.pump();
        expect(tester.binding.hasScheduledFrame, isTrue);

        rebuild(() => rows = [1, 2]);
        await tester.pumpAndSettle();
        expect(tester.binding.hasScheduledFrame, isFalse);

        final marksSliver = _SimpleMarks()..saving = {(0, 'a')};
        addTearDown(marksSliver.dispose);
        final scroll = ScrollController();
        addTearDown(scroll.dispose);

        await pumpApp(
          tester,
          SizedBox(
            width: 300,
            height: 200,
            child: CustomScrollView(
              controller: scroll,
              slivers: [
                const SliverToBoxAdapter(child: SizedBox(height: 1000)),
                MzSliverTable.builder(
                  rowCount: 3,
                  rowKey: (i) => i,
                  cellMarks: marksSliver,
                  columns: [
                    MzColumn(
                      id: 'a',
                      width: const MzColumnWidth.fixed(100),
                      text: (i) => 'a$i',
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.binding.hasScheduledFrame, isFalse);

        scroll.jumpTo(1000);
        await tester.pump();
        expect(tester.binding.hasScheduledFrame, isTrue);
      },
    );
  });

  group(
    'P1-4 & P1-5: custom editor host, text editor click, and IME composition',
    () {
      testWidgets(
        'MzCellEditorHost ignores caret-only moves and preserves custom value',
        (tester) async {
          final controller = MzTableController();
          addTearDown(controller.dispose);
          final updates = <MzCellEditUpdate>[];
          final ends = <MzCellEditEnd>[];
          MzCellEditorController? hostEdit;

          await pumpApp(
            tester,
            MzTable.builder(
              controller: controller,
              rowCount: 2,
              rowKey: (i) => i,
              navigation: const MzTableNavigation.cells(),
              editing: MzTableEditing(
                onEdit: (e) {
                  if (e is MzCellEditUpdate) updates.add(e);
                  if (e is MzCellEditEnd) ends.add(e);
                },
              ),
              columns: [
                MzColumn(
                  id: 'n',
                  width: const MzColumnWidth.fixed(140),
                  text: (i) => '${i * 10}',
                  type: MzColumnType.number(
                    value: (i) => i * 10,
                    editable: true,
                  ),
                  editor: (context, cell, draft) => MzCellEditorHost(
                    cell: cell,
                    draft: draft,
                    builder: (context, edit) {
                      hostEdit = edit;
                      return Focus(
                        focusNode: edit.focusNode,
                        child: const Text('custom'),
                      );
                    },
                  ),
                ),
              ],
            ),
          );

          controller.cursor.value = const MzCellPosition(
            row: 0,
            rowKey: 0,
            column: 'n',
            active: true,
          );
          await tester.pumpAndSettle();

          hostEdit!.setValue(999);
          updates.clear();
          hostEdit!.textController!.selection = const TextSelection.collapsed(
            offset: 0,
          );
          await tester.pump();

          expect(updates, isEmpty);
          expect(controller.endEdit(), isTrue);
          await tester.pump();
          expect(ends.single.value, 999);
        },
      );

      testWidgets(
        'clicking inside MzCellTextEditor clears entering mode for ArrowLeft',
        (tester) async {
          final controller = MzTableController();
          addTearDown(controller.dispose);

          await pumpApp(
            tester,
            MzTable.builder(
              controller: controller,
              rowCount: 2,
              rowKey: (i) => i,
              navigation: const MzTableNavigation.cells(),
              editing: const MzTableEditing(),
              columns: [
                MzColumn(
                  id: 'a',
                  width: const MzColumnWidth.fixed(120),
                  text: (i) => 'a$i',
                  editor: _textEditor,
                ),
                MzColumn(
                  id: 'b',
                  width: const MzColumnWidth.fixed(120),
                  text: (i) => 'b$i',
                  editor: _textEditor,
                ),
              ],
            ),
          );

          await tester.tapAt(cellCenterOf(tester, 0, 'b'));
          await tester.pump();
          tester.testTextInput.updateEditingValue(
            const TextEditingValue(
              text: 'hi',
              selection: TextSelection.collapsed(offset: 2),
            ),
          );
          await tester.pump();
          expect(controller.cursor.value?.active, isTrue);
          expect(controller.draft.entering, isTrue);

          await tester.tapAt(cellCenterOf(tester, 0, 'b'));
          await tester.pump();
          expect(controller.draft.entering, isFalse);

          await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
          await tester.pump();
          expect(controller.cursor.value?.column, 'b');
          expect(controller.cursor.value?.active, isTrue);
        },
      );

      testWidgets(
        'IME composition extension and commit replaces composing range cleanly',
        (tester) async {
          final controller = MzTableController();
          addTearDown(controller.dispose);

          await pumpApp(
            tester,
            MzTable.builder(
              controller: controller,
              rowCount: 2,
              rowKey: (i) => i,
              navigation: const MzTableNavigation.cells(),
              editing: const MzTableEditing(),
              columns: [
                MzColumn(
                  id: 'a',
                  width: const MzColumnWidth.fixed(120),
                  text: (i) => 'a$i',
                  editor: _textEditor,
                ),
              ],
            ),
          );

          await tester.tapAt(cellCenterOf(tester, 0, 'a'));
          await tester.pump();

          tester.testTextInput.updateEditingValue(
            const TextEditingValue(
              text: 'n',
              selection: TextSelection.collapsed(offset: 1),
              composing: TextRange(start: 0, end: 1),
            ),
          );
          await tester.pump();
          expect(controller.draft.text?.text, 'n');

          tester.testTextInput.updateEditingValue(
            const TextEditingValue(
              text: 'ni',
              selection: TextSelection.collapsed(offset: 2),
              composing: TextRange(start: 0, end: 2),
            ),
          );
          await tester.pump();
          expect(controller.draft.text?.text, 'ni');

          tester.testTextInput.updateEditingValue(
            const TextEditingValue(
              text: '你',
              selection: TextSelection.collapsed(offset: 1),
            ),
          );
          await tester.pump();
          expect(controller.draft.text?.text, '你');

          // Out-of-bounds platform IME composing range does not throw.
          tester
              .state<MzTableKeysState>(find.byType(MzTableKeys))
              .updateEditingValue(
                const TextEditingValue(
                  text: '你x',
                  selection: TextSelection.collapsed(offset: 2),
                  composing: TextRange(start: 0, end: 99),
                ),
              );
          await tester.pump();
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'IME composing bounds guard survives stale/inverted draft composing '
        'and shortened onEdit text without RangeError',
        (tester) async {
          final malformedText = _StaleComposingTextController();
          final customDraft = _StaleComposingDraft(malformedText);
          final controller = _StaleComposingTableController(customDraft);
          addTearDown(controller.dispose);

          await pumpApp(
            tester,
            MzTable.builder(
              controller: controller,
              rowCount: 2,
              rowKey: (i) => i,
              navigation: const MzTableNavigation.cells(),
              editing: const MzTableEditing(),
              columns: [
                MzColumn(
                  id: 'a',
                  width: const MzColumnWidth.fixed(120),
                  text: (i) => 'a$i',
                  editor: _textEditor,
                ),
              ],
            ),
          );

          await tester.tapAt(cellCenterOf(tester, 0, 'a'));
          await tester.pump();

          final keys = tester.state<MzTableKeysState>(find.byType(MzTableKeys))
            // Open editor via IME composition.
            ..updateEditingValue(
              const TextEditingValue(
                text: 'a',
                selection: TextSelection.collapsed(offset: 1),
                composing: TextRange(start: 0, end: 1),
              ),
            );
          await tester.pump();
          expect(controller.draft.text?.text, 'a');

          // Case 1: stale out-of-bounds composing range (end > length).
          malformedText.forcedComposing = const TextRange(start: 0, end: 99);
          keys.updateEditingValue(
            const TextEditingValue(
              text: 'ab',
              selection: TextSelection.collapsed(offset: 2),
              composing: TextRange(start: 0, end: 2),
            ),
          );
          malformedText.forcedComposing = null;
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(malformedText.text, 'aab');

          // Case 2: non-normalized inverted composing range (start > end).
          malformedText.forcedComposing = const TextRange(start: 2, end: 0);
          keys.updateEditingValue(
            const TextEditingValue(
              text: 'c',
              selection: TextSelection.collapsed(offset: 1),
            ),
          );
          malformedText.forcedComposing = null;
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(malformedText.text, 'aabc');

          // Case 3: onEdit clears draft text while IME opens with composing.
          final truncController = MzTableController();
          addTearDown(truncController.dispose);
          await pumpApp(
            tester,
            MzTable.builder(
              controller: truncController,
              rowCount: 2,
              rowKey: (i) => i,
              navigation: const MzTableNavigation.cells(),
              editing: MzTableEditing(
                onEdit: (event) {
                  if (event is MzCellEditStart) {
                    truncController.draft.text?.text = '';
                  }
                },
              ),
              columns: [
                MzColumn(
                  id: 'a',
                  width: const MzColumnWidth.fixed(120),
                  text: (i) => 'a$i',
                  editor: _textEditor,
                ),
              ],
            ),
          );
          await tester.tapAt(cellCenterOf(tester, 0, 'a'));
          await tester.pump();
          tester
              .state<MzTableKeysState>(find.byType(MzTableKeys))
              .updateEditingValue(
                const TextEditingValue(
                  text: 'ni',
                  selection: TextSelection.collapsed(offset: 2),
                  composing: TextRange(start: 0, end: 2),
                ),
              );
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(truncController.draft.text?.text, isEmpty);
          expect(truncController.draft.text?.value.composing, TextRange.empty);
        },
      );

      testWidgets(
        'commitEdit enterMove does not clobber edit reopened inside onEdit',
        (tester) async {
          final controller = MzTableController();
          addTearDown(controller.dispose);
          var reopened = false;

          await pumpApp(
            tester,
            MzTable.builder(
              controller: controller,
              rowCount: 3,
              rowKey: (i) => i,
              navigation: const MzTableNavigation.cells(),
              editing: MzTableEditing(
                enterMove: MzEnterMove.down,
                onEdit: (e) {
                  if (e is MzCellEditEnd && !reopened) {
                    reopened = true;
                    controller.cursor.value = const MzCellPosition(
                      row: 2,
                      rowKey: 2,
                      column: 'a',
                      active: true,
                    );
                  }
                },
              ),
              columns: [
                MzColumn(
                  id: 'a',
                  width: const MzColumnWidth.fixed(120),
                  text: (i) => 'a$i',
                  editor: _textEditor,
                ),
              ],
            ),
          );

          await tapCell(tester, 0, 'a');
          await sendKey(tester, LogicalKeyboardKey.f2);
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pumpAndSettle();

          expect(controller.cursor.value?.row, 2);
          expect(controller.cursor.value?.active, isTrue);
        },
      );
    },
  );

  group('P1-6 & P1-7: theme layout equality and disabled row navigation', () {
    test('equalsLayoutForRows detects MzTableState font metric changes', () {
      const a = MzTableThemeData(
        rowTextStyle: WidgetStateProperty<TextStyle?>.fromMap({
          MzTableState.highlighted: TextStyle(fontSize: 14),
          WidgetState.any: TextStyle(fontSize: 13),
        }),
      );
      const b = MzTableThemeData(
        rowTextStyle: WidgetStateProperty<TextStyle?>.fromMap({
          MzTableState.highlighted: TextStyle(fontSize: 24),
          WidgetState.any: TextStyle(fontSize: 13),
        }),
      );
      expect(a.equalsLayoutForRows(b), isFalse);
    });

    test('mzMoveCell never walks horizontally inside a disabled row', () {
      final grid = MzCellGrid(
        rowCount: 3,
        columnCount: 3,
        isRow: (r) => r != 1,
        canFocus: (_, _) => true,
      );
      expect(mzMoveCell(grid, 1, 0, MzTableMove.right)?.row, isNot(1));
      expect(mzMoveCell(grid, 1, 2, MzTableMove.left)?.row, isNot(1));
      expect(mzMoveCell(grid, 1, 0, MzTableMove.rowEnd)?.row, isNot(1));
    });
  });

  group('P1-8: clipboard all-disabled copy', () {
    testWidgets(
      'copying selection over only disabled rows does not wipe clipboard',
      (tester) async {
        String? clipboard = 'KEEP-ME';
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              clipboard = (call.arguments as Map)['text'] as String?;
            }
            if (call.method == 'Clipboard.getData') {
              return <String, Object?>{'text': clipboard};
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );

        final controller = MzTableController();
        addTearDown(controller.dispose);

        await pumpApp(
          tester,
          MzTable.builder(
            controller: controller,
            rowCount: 2,
            rowKey: (i) => i,
            style: MzTableStyle(row: (_) => const MzRowStyle(enabled: false)),
            navigation: const MzTableNavigation.cells(),
            selection: const MzTableSelection.cells(),
            clipboard: const MzTableClipboard(),
            columns: [
              MzColumn(
                id: 'a',
                width: const MzColumnWidth.fixed(100),
                text: (i) => 'a$i',
              ),
            ],
          ),
        );

        controller.range.setRange(const MzCellRange(0, 'a', 1, 'a'));
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();

        expect(clipboard, 'KEEP-ME');
      },
    );
  });

  group('P1-9 & P1-10: scrollbar hit priority & textCacheSize zero', () {
    testWidgets(
      'pressing overlay vertical scrollbar thumb does not focus cell beneath',
      (tester) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);

        await pumpApp(
          tester,
          SizedBox(
            width: 300,
            height: 200,
            child: MzTableTheme(
              data: const MzTableThemeData(
                scrollbars: MzTableScrollbars(thumbVisibility: true),
              ),
              child: MzTable.builder(
                controller: controller,
                rowCount: 40,
                rowKey: (i) => i,
                navigation: const MzTableNavigation.cells(),
                columns: [
                  MzColumn(
                    id: 'a',
                    width: const MzColumnWidth.fixed(290),
                    text: (i) => 'a$i',
                  ),
                ],
              ),
            ),
          ),
        );

        final tableRect = tester.getRect(find.byType(MzTable));
        await tester.tapAt(Offset(tableRect.right - 4, tableRect.top + 60));
        await tester.pump();
        expect(controller.cursor.value, isNull);
      },
    );

    testWidgets('MzColumnWidth.fit with textCacheSize 0 lays out cleanly', (
      tester,
    ) async {
      await pumpApp(
        tester,
        MzTable.builder(
          rowCount: 5,
          rowKey: (i) => i,
          performance: const MzTablePerformance.engine(textCacheSize: 0),
          columns: [
            MzColumn(
              id: 'a',
              width: const MzColumnWidth.fit(),
              text: (i) => 'Row value $i',
            ),
          ],
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('P1-11 & P1-12: context menu null transition & row swiping', () {
    testWidgets(
      'removing contextMenuBuilder while menu is open closes cleanly',
      (tester) async {
        late StateSetter rebuild;
        var enabled = true;

        await pumpApp(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MzTable.builder(
                rowCount: 2,
                rowKey: (i) => i,
                contextMenuBuilder: enabled
                    ? (context, details) => const Text('CtxMenu')
                    : null,
                columns: [
                  MzColumn(
                    id: 'a',
                    width: const MzColumnWidth.fixed(120),
                    text: (i) => 'a$i',
                  ),
                ],
              );
            },
          ),
        );

        await tester.tapAt(
          cellCenterOf(tester, 0, 'a'),
          buttons: kSecondaryMouseButton,
        );
        await tester.pumpAndSettle();
        expect(find.text('CtxMenu'), findsOneWidget);

        rebuild(() => enabled = false);
        await tester.pumpAndSettle();
        expect(find.text('CtxMenu'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'row swiping clamps wide actions on narrow viewport and closes mid-swipe',
      (tester) async {
        late StateSetter rebuild;
        var swipeOn = true;

        await pumpApp(
          tester,
          SizedBox(
            width: 140,
            height: 200,
            child: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return MzTable.builder(
                  rowCount: 2,
                  rowKey: (i) => i,
                  rowSwiping: swipeOn
                      ? MzRowSwiping(
                          end: [
                            MzSwipeAction(label: 'Archive', onPressed: (_) {}),
                            MzSwipeAction(label: 'Delete', onPressed: (_) {}),
                            MzSwipeAction(label: 'More', onPressed: (_) {}),
                          ],
                        )
                      : null,
                  columns: [
                    MzColumn(
                      id: 'a',
                      width: const MzColumnWidth.fixed(140),
                      text: (i) => 'a$i',
                    ),
                  ],
                );
              },
            ),
          ),
        );

        await tester.drag(find.byType(MzTable), const Offset(-100, 0));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        rebuild(() => swipeOn = false);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('P1-13 & P1-14: span merge checks and single-line clip alignment', () {
    test(
      'mergesUp returns false when adjacent rows have mismatched spanCols',
      () {
        final colA = MzColumn(
          id: 'a',
          width: const MzColumnWidth.fixed(100),
          text: (_) => 'same',
          spanRows: true,
        );
        final colB = MzColumn(
          id: 'b',
          width: const MzColumnWidth.fixed(100),
          text: (_) => 'b',
        );
        final plan = MzColumnPlan([colA, colB]);
        final geom = MzCellGeometry(
          MzMergedCells(
            columnSpan: (row, col) => col.id == 'a' && row == 0 ? 2 : 1,
          ),
          MzTableBuilderDelegate(rowCount: 2, rowKey: (i) => i),
          [colA, colB],
          plan: plan,
        );
        expect(geom.mergesUp(1, colA), isFalse);
      },
    );

    testWidgets(
      'single-line right-aligned TextOverflow.clip lays out at cell width',
      (tester) async {
        await pumpApp(
          tester,
          MzTable.builder(
            rowCount: 1,
            rowKey: (i) => i,
            columns: [
              MzColumn(
                id: 'a',
                width: const MzColumnWidth.fixed(160),
                text: (_) => '99',
                numeric: true,
                textOverflow: TextOverflow.clip,
              ),
            ],
          ),
        );
        expect(tester.takeException(), isNull);
        final row = renderRow(tester, dataRow(0));
        expect(row.debugCellTexts['a'], '99');
      },
    );
  });

  group('P1-15: MzResizeChain minimized strip & non-finite guards', () {
    test(
      'MzResizeChain preserves minimized strip and ignores non-finite delta',
      () {
        const a = MzColumn(
          id: 'a',
          width: MzColumnWidth.resizable(100, minExtent: 40),
        );
        const b = MzColumn(
          id: 'b',
          width: MzColumnWidth.resizable(44, minExtent: 20),
          minimized: true,
        );
        final plan = MzColumnPlan(const [a, b]);
        final sol = plan.solve(300);
        final chain = MzResizeChain.of(
          plan,
          sol,
          'a',
          (_) => true,
          strips: true,
        )!;

        expect(chain.update(double.nan).widths['a'], isNull);
        expect(chain.update(double.infinity).widths['a'], isNull);

        final moved = chain.update(20);
        expect(moved.minimized['b'], isNot(false));
        expect(chain.columnIds, containsAll(['a', 'b']));
      },
    );

    test(
      'MzPinShadow rejects non-finite width and allows infinity appearDistance',
      () {
        expect(() => MzPinShadow(width: double.infinity), throwsAssertionError);
        expect(() => MzPinShadow(width: double.nan), throwsAssertionError);
        expect(
          () => MzPinShadow(appearDistance: double.nan),
          throwsAssertionError,
        );
        expect(
          const MzPinShadow(appearDistance: double.infinity).appearDistance,
          double.infinity,
        );
      },
    );
  });

  group('P1-16: NaN-safe filter set helpers and IME sync', () {
    test('mzFilterSetHas and mzFilterSetRemove handle double.nan safely', () {
      final set = <Object?>{double.nan, 1.0};
      expect(mzFilterSetHas(set, double.nan), isTrue);
      expect(mzFilterSetHas(set, 2.0), isFalse);
      mzFilterSetRemove(set, double.nan);
      expect(mzFilterSetHas(set, double.nan), isFalse);
      expect(set, {1.0});
    });

    testWidgets(
      'MzFilterDraft.follow silent updates displayed typed filter box text',
      (tester) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        const col = MzColumn(id: 'name', width: MzColumnWidth.fixed(120));

        await pumpApp(
          tester,
          MzTypedFilterBox(
            controller: controller,
            field: MzColumnFilterField(
              column: col,
              kind: MzFilterInputKind.text,
              input: const MzColumnFilterInput(columnId: 'name', text: 'alpha'),
              onChanged: (_) {},
              values: () => null,
              label: 'Filter',
            ),
          ),
        );
        expect(find.text('alpha'), findsOneWidget);

        controller.filterDraftOf('name').follow('beta', silent: true);
        await tester.pump();
        expect(find.text('beta'), findsOneWidget);
      },
    );
  });

  group('P1-17: column menu, capability guard, header metrics & fold', () {
    testWidgets(
      'MzColumnMenuDetails.sections are unmodifiable and respect capabilities',
      (tester) async {
        MzColumnMenuDetails? captured;
        final hidingEvents = <MzColumnHidingChange>[];

        await pumpApp(
          tester,
          MzTableSlots(
            columnMenuBuilder: (context, details) {
              captured = details;
              return const SizedBox(width: 80, height: 40);
            },
            child: MzTable.builder(
              rowCount: 2,
              rowKey: (i) => i,
              columnHiding: MzColumnHiding(onChanged: hidingEvents.add),
              sorting: MzTableSorting(sortKeys: const [], onSort: (_) {}),
              columnMenu: const MzColumnMenu(),
              columns: [
                MzColumn(
                  id: 'locked',
                  title: 'Locked',
                  width: const MzColumnWidth.fixed(120),
                  text: (i) => 'r$i',
                  actions: const {MzColumnAction.menu},
                ),
                MzColumn(
                  id: 'other',
                  title: 'Other',
                  width: const MzColumnWidth.fixed(120),
                  text: (i) => 'o$i',
                ),
              ],
            ),
          ),
        );

        await tester.tapAt(
          cellRect(tester, headerRow(), 'locked')!.center,
          buttons: kSecondaryMouseButton,
        );
        await tester.pumpAndSettle();

        expect(captured, isNotNull);
        expect(() => captured!.sections.add(const []), throwsUnsupportedError);
        if (captured!.sections.isNotEmpty) {
          expect(
            () => captured!.sections.first.add(
              const MzColumnMenuItem(MzColumnMenuAction.hide, 'x'),
            ),
            throwsUnsupportedError,
          );
        }

        captured!.onChosen(
          const MzColumnMenuItem(MzColumnMenuAction.hide, 'h'),
        );
        captured!.onChosen(
          const MzColumnMenuItem(MzColumnMenuAction.minimize, 'm'),
        );
        await tester.pump();
        expect(hidingEvents, isEmpty);
      },
    );

    test('mzHeaderMetricsOf matches collapsed ancestor parity', () {
      final metrics = mzHeaderMetricsOf(const [
        MzColumnGroup(
          id: 'g',
          label: 'G',
          collapsible: true,
          expanded: false,
          children: [
            MzColumnGroup(
              id: 'nested',
              label: 'N',
              children: [
                MzColumn(
                  id: 'a',
                  title: 'A',
                  headerExtent: 64,
                  width: MzColumnWidth.fixed(100),
                ),
              ],
            ),
          ],
        ),
      ]);
      expect(metrics.bandDepth, 2);
      expect(metrics.headerExtent, 64);
    });

    testWidgets('collapsing a column group ends active cell edit cleanly', (
      tester,
    ) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      var expanded = true;
      late StateSetter rebuild;

      await pumpApp(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return MzTable.builder(
              controller: controller,
              rowCount: 2,
              rowKey: (i) => i,
              header: MzTableHeader(
                onFoldChanged: (e) => rebuild(() => expanded = e.expanded),
              ),
              navigation: const MzTableNavigation.cells(),
              editing: const MzTableEditing(),
              columns: [
                MzColumnGroup(
                  id: 'g',
                  label: 'Group',
                  collapsible: true,
                  expanded: expanded,
                  children: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.fixed(100),
                      text: (i) => 'a$i',
                      editor: _textEditor,
                    ),
                    MzColumn(
                      id: 'b',
                      title: 'B',
                      width: const MzColumnWidth.fixed(100),
                      text: (i) => 'b$i',
                      editor: _textEditor,
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      );

      controller.cursor.value = const MzCellPosition(
        row: 0,
        rowKey: 0,
        column: 'b',
        active: true,
      );
      await tester.pumpAndSettle();
      expect(controller.cursor.value?.active, isTrue);

      await tester.tap(find.text('Group'));
      await tester.pumpAndSettle();
      expect(controller.cursor.value?.active ?? false, isFalse);
    });
  });
}

class _StaleComposingTextController extends TextEditingController {
  TextRange? forcedComposing;

  @override
  TextEditingValue get value {
    final base = super.value;
    final forced = forcedComposing;
    if (forced == null) return base;
    return TextEditingValue(
      text: base.text,
      selection: base.selection,
      composing: forced,
    );
  }

  @override
  set value(TextEditingValue newValue) {
    forcedComposing = null;
    super.value = newValue;
  }
}

class _StaleComposingDraft extends MzEditDraft {
  _StaleComposingDraft(this._controller);

  final _StaleComposingTextController _controller;

  @override
  TextEditingController? get text => super.text != null ? _controller : null;

  @override
  void begin(
    MzTableVicinity cell, {
    Object? value,
    String? text,
    String? typed,
    bool moved = false,
  }) {
    super.begin(cell, value: value, text: text, typed: typed, moved: moved);
    if (text != null) _controller.value = TextEditingValue(text: typed ?? text);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}

class _StaleComposingTableController extends MzTableController {
  _StaleComposingTableController(this._customDraft);

  final MzEditDraft _customDraft;

  @override
  MzEditDraft get draft => _customDraft;

  @override
  MzEditDraft? get existingDraft => _customDraft;

  @override
  void dispose() {
    _customDraft.dispose();
    super.dispose();
  }
}
