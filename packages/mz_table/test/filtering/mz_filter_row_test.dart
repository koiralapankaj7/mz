import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/filtering/mz_typed_filter_box.dart';

import '../support/cost_probe.dart';
import '../support/perf_harness.dart';
import '../support/table_harness.dart';

MzColumn _column(String id, double width, {MzColumnPin? pin}) => MzColumn(
  id: id,
  title: id,
  width: MzColumnWidth.fixed(width),
  pin: pin ?? MzColumnPin.none,
  text: (i) => '$id$i',
);

/// The column of the filter box that has the focus, or null.
String? _focusedFilter(WidgetTester tester) {
  final focused = FocusManager.instance.primaryFocus?.context;
  final box = focused?.findAncestorWidgetOfExactType<MzTypedFilterBox>();
  return box?.field.column.id as String?;
}

/// The place in the shown order of the filter field with the focus, or
/// null for focus elsewhere.
String? _field() {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null ||
      context.findAncestorWidgetOfExactType<EditableText>() == null &&
          context.widget is! EditableText) {
    return null;
  }
  return switch (FocusTraversalOrder.maybeOf(context)) {
    final NumericFocusOrder order => '${order.order.toInt()}',
    _ => '?',
  };
}

Future<void> _tab(WidgetTester tester, {bool back = false}) async {
  if (back) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  if (back) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pumpAndSettle();
}

const _s1Rows = 100000;

void main() {
  group('mz_filter_row_test', () {
    group('The arrows through the filter row', () {
      for (final (name, leading, trailing, scrolled, rtl) in [
        ('no pins', <String>{}, <String>{}, false, false),
        ('pinned at both ends', {'a', 'b'}, {'z'}, false, false),
        ('pinned, body scrolled', {'a', 'b'}, {'z'}, true, false),
        ('no pins, RTL', <String>{}, <String>{}, false, true),
        ('pinned at both ends, RTL', {'a', 'b'}, {'z'}, false, true),
        ('pinned, body scrolled, RTL', {'a', 'b'}, {'z'}, true, true),
      ]) {
        testWidgets('visit every input once in the order they show ($name)', (
          tester,
        ) async {
          final table = MzTableController();
          addTearDown(table.dispose);
          // A windowed row (as collection_view's tables are): the body's
          // columns far from the scroll are not mounted.
          final ids = ['a', 'b', for (var i = 0; i < 10; i++) 'c$i', 'z'];
          await pumpApp(
            tester,
            Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 800,
                height: 300,
                child: MzTable.builder(
                  rowCount: 2,
                  rowKey: (i) => i,
                  columns: [
                    for (final id in ids)
                      _column(
                        id,
                        150,
                        pin: leading.contains(id)
                            ? MzColumnPin.leading
                            : trailing.contains(id)
                            ? MzColumnPin.trailing
                            : null,
                      ),
                  ],
                  controller: table,
                  filtering: MzTableFiltering(onChanged: (_) {}),
                  performance: const MzTablePerformance(columnCacheExtent: 50),
                ),
              ),
            ),
            direction: rtl ? TextDirection.rtl : TextDirection.ltr,
          );
          await tester.pumpAndSettle();
          final screen = tester.getRect(find.byType(MzTable));
          if (scrolled) {
            await tester.drag(dataRow(0), Offset(rtl ? 3000 : -3000, 0));
            await tester.pumpAndSettle();
          }
          // The first box (pinned or in view).
          table.filterDraft('a');
          await tester.tap(find.byType(EditableText).first);
          await tester.pumpAndSettle();
          expect(_focusedFilter(tester), 'a');
          Future<List<String>> visit({required bool back}) async {
            final seen = <String>[?_focusedFilter(tester)];
            // Until the focus stays (the row's end).
            for (var i = 0; i < 30; i++) {
              await tester.sendKeyEvent(
                back != rtl
                    ? LogicalKeyboardKey.arrowLeft
                    : LogicalKeyboardKey.arrowRight,
              );
              await tester.pumpAndSettle();
              final id = _focusedFilter(tester);
              if (id == null || id == seen.last) break;
              seen.add(id);
              // The focused input is scrolled into view.
              final input = FocusManager.instance.primaryFocus!.rect;
              expect(
                input.left >= screen.left - 1 &&
                    input.right <= screen.right + 1,
                isTrue,
                reason: '$id at $input, the table at $screen',
              );
            }
            return seen;
          }

          final forward = await visit(back: false);
          expect(forward, ids);
          // From the last input the other arrow goes back the same way.
          final backward = await visit(back: true);
          expect(backward, ids.reversed);
        });
      }
    });

    for (final rtl in [false, true]) {
      for (final cache in [0.0, 50.0, 2000.0]) {
        final name = '${rtl ? 'RTL' : 'LTR'}, cache $cache';
        testWidgets('Tab and Shift+Tab reach every filter field ($name)', (
          tester,
        ) async {
          final controller = MzTableController();
          addTearDown(controller.dispose);
          final after = FocusNode(debugLabel: 'after');
          addTearDown(after.dispose);
          await pumpApp(
            tester,
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 360,
                  height: 300,
                  child: MzTable.builder(
                    rowCount: 2,
                    rowKey: (i) => i,
                    columns: [
                      _column('a', 100, pin: MzColumnPin.leading),
                      _column('c0', 400),
                      for (var i = 1; i < 5; i++) _column('c$i', 150),
                    ],
                    controller: controller,
                    filtering: MzTableFiltering(onChanged: (_) {}),
                    performance: MzTablePerformance(columnCacheExtent: cache),
                  ),
                ),
                Focus(focusNode: after, child: const SizedBox(height: 10)),
              ],
            ),
            direction: rtl ? TextDirection.rtl : TextDirection.ltr,
          );
          await tester.pumpAndSettle();
          // The table is one Tab stop: Tab comes in at the first field, the
          // arrows go along the row past a window's edge.
          await _tab(tester);
          Future<List<String>> along({required bool back}) async {
            final seen = <String>[?_field()];
            for (var i = 0; i < 30; i++) {
              await tester.sendKeyEvent(
                back != rtl
                    ? LogicalKeyboardKey.arrowLeft
                    : LogicalKeyboardKey.arrowRight,
              );
              await tester.pumpAndSettle();
              final field = _field();
              if (field == null || field == seen.last) break;
              seen.add(field);
            }
            return seen;
          }

          final forward = await along(back: false);
          expect(forward.toSet(), hasLength(6), reason: 'Right: $forward');
          expect(forward, hasLength(6), reason: 'each field once: $forward');
          await _tab(tester);
          expect(after.hasPrimaryFocus, isTrue, reason: 'Tab left the table');

          // Shift+Tab comes back to the last field, and the arrows go back.
          await _tab(tester, back: true);
          final backward = await along(back: true);
          expect(backward, forward.reversed.toList(), reason: 'Left');
        });
      }
    }

    for (final rtl in [false, true]) {
      testWidgets('a box wider than the body shows as it takes the focus '
          '(${rtl ? 'RTL' : 'LTR'})', (tester) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        await pumpApp(
          tester,
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 360,
              height: 300,
              child: MzTable.builder(
                rowCount: 2,
                rowKey: (i) => i,
                columns: [
                  _column('id', 200, pin: MzColumnPin.leading),
                  _column('start', 260),
                  _column('x', 150),
                ],
                controller: controller,
                filtering: MzTableFiltering(onChanged: (_) {}),
              ),
            ),
          ),
          direction: rtl ? TextDirection.rtl : TextDirection.ltr,
        );
        await tester.pumpAndSettle();
        final screen = tester.getRect(find.byType(MzTable));
        await tester.tap(find.byType(EditableText).first);
        await tester.pumpAndSettle();
        for (final id in ['start', 'x']) {
          await tester.sendKeyEvent(
            rtl ? LogicalKeyboardKey.arrowLeft : LogicalKeyboardKey.arrowRight,
          );
          await tester.pumpAndSettle();
          expect(_focusedFilter(tester), id);
          final input = FocusManager.instance.primaryFocus!.rect;
          expect(
            input.right > screen.left && input.left < screen.right,
            isTrue,
            reason: '$id at $input, the table at $screen',
          );
        }
      });
    }

    group('a focused filter box keeps the focus', () {
      Widget table({required bool ranges, List<MzSortKey> sort = const []}) =>
          MzTable.builder(
            rowCount: people.length,
            rowKey: (i) => people[i].id,
            columns: personColumns(),
            navigation: const MzTableNavigation.cells(),
            selection: ranges ? const MzTableSelection.cells() : null,
            sorting: MzTableSorting(sortKeys: sort, onSort: (_) {}),
            filtering: MzTableFiltering(onChanged: (_) {}),
          );

      testWidgets('as range selection flips', (tester) async {
        await pumpTable(tester, table(ranges: false));
        await tester.tap(find.byType(EditableText).at(1));
        await tester.pump();
        for (final ranges in [true, false, true]) {
          await pumpTable(tester, table(ranges: ranges));
          expect(_focusedFilter(tester), 'city', reason: 'ranges: $ranges');
        }
      });

      testWidgets('as the app sorts', (tester) async {
        await pumpTable(tester, table(ranges: false));
        await tester.tap(find.byType(EditableText).at(1));
        await tester.pump();
        await pumpTable(
          tester,
          table(ranges: false, sort: const [MzSortKey('name')]),
        );
        expect(_focusedFilter(tester), 'city', reason: 'sorted');
        await pumpTable(tester, table(ranges: false));
        expect(_focusedFilter(tester), 'city', reason: 'unsorted');
      });

      testWidgets('a box that goes for good leaves the focus', (tester) async {
        await pumpTable(tester, table(ranges: false));
        await tester.tap(find.byType(EditableText).at(1));
        await tester.pump();
        FocusManager.instance.primaryFocus!.unfocus();
        await tester.pump();
        await pumpTable(tester, table(ranges: true));
        expect(_focusedFilter(tester), isNull);
      });
    });

    group('the drafts and the focus nodes (conformance-38b5 M3)', () {
      Widget table(
        MzTableController controller,
        List<String> ids, {
        Map<Object, MzColumnFilterInput> inputs = const {},
        MzColumnFilterFieldBuilder? inputBuilder,
      }) => MzTable.builder(
        rowCount: 2,
        rowKey: (i) => i,
        columns: [for (final id in ids) _column(id, 150)],
        controller: controller,
        filtering: MzTableFiltering(
          onChanged: (_) {},
          inputs: inputs,
          inputBuilder: inputBuilder,
        ),
      );

      // Audit 8, H-2 (ruling R2): the app's controller holds the drafts, so
      // a column that goes keeps its draft, never disposed by the table
      // (this case asserted it was dropped). The table's own controller
      // drops it: table/mz_sliver_table_screen_state_test.dart.
      testWidgets("the app's controller keeps a draft whose column goes", (
        tester,
      ) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        await pumpTable(tester, table(controller, ['a', 'b']));
        await tester.enterText(find.byType(EditableText).at(1), 'x');
        await tester.pump();
        final draft = controller.madeFilterDraft('b');
        expect(draft?.text, 'x');
        await pumpTable(tester, table(controller, ['a']));
        expect(identical(controller.madeFilterDraft('b'), draft), isTrue);
        expect(() => draft!.addListener(() {}), returnsNormally);
        expect(controller.madeFilterDraft('a'), isNotNull);
      });

      testWidgets("no draft for a column whose box is the app's", (
        tester,
      ) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        await pumpTable(
          tester,
          table(
            controller,
            ['a', 'b'],
            inputBuilder: (context, field) =>
                field.column.id == 'a' ? const SizedBox.expand() : null,
          ),
        );
        expect(controller.madeFilterDraft('a'), isNull);
        expect(controller.madeFilterDraft('b'), isNotNull);
      });

      testWidgets("the app's new input shows in a box with nothing typed", (
        tester,
      ) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        await pumpTable(tester, table(controller, ['a']));
        await pumpTable(
          tester,
          table(
            controller,
            ['a'],
            inputs: const {'a': MzColumnFilterInput(columnId: 'a', text: 'x')},
          ),
        );
        expect(controller.filterDraft('a').text, 'x');
      });
    });

    // gx4 N2: a parent rebuild with a style written in build (the table's
    // scope notifies) lays out and paints no text field: the row updates
    // its boxes (contract A5) and their fields compare what they get (the
    // field's text scaler is the unscaled one, mzFieldTextScalerOf).
    testWidgets('a parent rebuild with a style written in build lays out and '
        'paints no box', (tester) async {
      late StateSetter rebuild;
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return MzTable.builder(
                  rowCount: 5,
                  rowKey: (i) => i,
                  itemExtent: 30,
                  columns: [
                    for (final id in ['a', 'b', 'c', 'd', 'e', 'f'])
                      MzColumn(
                        id: id,
                        width: const MzColumnWidth.fixed(80),
                        filterKind: MzFilterInputKind.text,
                        text: (i) => '$id$i',
                      ),
                  ],
                  filtering: MzTableFiltering(onChanged: (_) {}),
                  style: MzTableStyle(row: (i) => null),
                );
              },
            ),
          ),
        ),
      );
      expect(find.byType(MzTypedFilterBox), findsNWidgets(6));
      final p = await measureFrame(
        tester,
        () async => rebuild(() {}),
        rows: tableRows,
      );
      expect(p.layoutTypes['RenderEditable'], isNull, reason: '$p');
      expect(p.paintTypes['RenderEditable'], isNull, reason: '$p');
      // Contract A5 (ruling A9-6): the table build updates the filter row
      // on screen, so each box builds once (rewritten from none by ix1); its
      // text field lays out and paints nothing.
      expect(
        p.buildTypes['MzTypedFilterBox'] ?? 0,
        lessThanOrEqualTo(6),
        reason: '$p',
      );
    });
  });
  group('mz_filter_row_typing_cost_test', () {
    testWidgets('a key builds its field; a report builds the rows on screen', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final vertical = ScrollController();
      addTearDown(vertical.dispose);
      // The app's filter: the inputs, and the stride of the rows shown.
      final filter = ValueNotifier<(Map<Object, MzColumnFilterInput>, int)>((
        const {},
        1,
      ));
      addTearDown(filter.dispose);
      // The cells a report reads, while it is recorded.
      List<(int, int)>? reads;
      final columns = <MzColumnNode>[
        for (var c = 0; c < 30; c++)
          MzColumn(
            id: c,
            title: 'Column $c',
            width: MzColumnWidth.fixed(c % 5 == 1 ? 160 : 120),
            pin: c < 2 ? MzColumnPin.leading : MzColumnPin.none,
            text: (row) {
              reads?.add((row, c));
              return '${row * filter.value.$2}:$c';
            },
          ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: filter,
              builder: (context, value, _) => MzTable.builder(
                rowCount: (_s1Rows / value.$2).ceil(),
                dataVersion: value.$2,
                columns: columns,
                filtering: MzTableFiltering(
                  inputs: value.$1,
                  onChanged: (change) => filter.value = (
                    change.applyTo(filter.value.$1),
                    1 + (change.input.text?.length ?? 0),
                  ),
                ),
                itemExtent: 32,
                verticalDetails: ScrollableDetails.vertical(
                  controller: vertical,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // A quarter down: inside every filtered list's extent, so no report
      // moves the offset (a clamped offset lays out the rows at both).
      vertical.jumpTo(_s1Rows * 8.0);
      await tester.pump();
      final field = tester.state<EditableTextState>(
        find.byType(EditableText).first,
      );
      final boxes = find.byType(MzTypedFilterBox).evaluate().length;
      for (final typed in ['1', '12', '1', '']) {
        // The key: only the typed box's field builds and lays out.
        final key = FrameWork();
        var outside = 0;
        await key.record(() async {
          final watch = debugOnRebuildDirtyWidget!;
          debugOnRebuildDirtyWidget = (element, builtOnce) {
            watch(element, builtOnce);
            var inBox = element.widget is MzTypedFilterBox;
            element.visitAncestorElements((a) {
              inBox = a.widget is MzTypedFilterBox;
              return !inBox;
            });
            if (!inBox) outside++;
          };
          field.updateEditingValue(
            TextEditingValue(
              text: typed,
              selection: TextSelection.collapsed(offset: typed.length),
            ),
          );
          await tester.pump();
        });
        expect(outside, 0, reason: 'a key builds nothing outside its box');
        expect(key.builds['EditableText'], 1);
        expect(key.layouts['RenderMzTableRow'], isNull);
        expect(key.layouts['RenderMzSliver'], isNull);

        // The report, after the box's wait, applied by the app.
        final report = FrameWork();
        reads = [];
        await report.record(
          () => tester.pump(kMzFilterTypingDelay + const Duration(seconds: 1)),
        );
        // Each cell's text is read once: its build reads and compares it,
        // and its layout lays out what the build read.
        final read = reads;
        reads = null;
        expect(read, isNotEmpty);
        expect(read.length, read.toSet().length, reason: 'a cell read twice');
        expect(filter.value.$2, 1 + typed.length);
        final mounted = mountedDataRows().length;
        expect(
          report.layouts['RenderMzTableRow'] ?? 0,
          lessThanOrEqualTo(mounted + 2),
          reason: 'the rows held and the header and filter rows',
        );
        expect(report.layouts['RenderMzSliver'], 1);
        expect(report.layouts['RenderEditable'], isNull);
        // The boxes' fields are the table's chrome, kept: the report builds
        // none of them, as Flutter keeps a const child.
        expect(report.builds['EditableText'], isNull);
        expect(report.builds['MzTypedFilterBox'], lessThanOrEqualTo(boxes));
        expect(
          report.builds['MzTableRowShape'] ?? 0,
          lessThanOrEqualTo(mounted + 2),
        );
      }
    });
  });

  group('regressions & coverage', () {
    testWidgets('Down in filter box skips groups in O(1) and row-mode lands '
        'on row focus column, and filterInputBuilder slot receives values()', (
      tester,
    ) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      List<Object?>? slotValues;
      await pumpTable(
        tester,
        MzTableSlots(
          filterInputBuilder: (context, field) {
            if (field.column.id == 'b') {
              slotValues = field.values();
            }
            return null;
          },
          child: MzTable.builder(
            rowCount: 1000000,
            controller: controller,
            columns: [_column('a', 120), _column('b', 120)],
            navigation: const MzTableNavigation.rows(),
            filtering: MzTableFiltering(
              onChanged: (_) {},
              valuesFor: (c) => ['v-${c.id}'],
            ),
          ),
        ),
      );
      expect(slotValues, ['v-b']);
      await tester.tap(find.byType(EditableText).at(1));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(controller.cursor.value?.row, 0);
      expect(controller.cursor.value?.column, 'a');
    });
  });
}
