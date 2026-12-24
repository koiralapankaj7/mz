import 'package:flutter/gestures.dart'
    show PointerScrollEvent, kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/filtering/mz_typed_filter_box.dart'
    show kMzFilterTypingDelay;
import 'package:mz_table/src/material/mz_material_filter_dialog.dart';

import '../support/semantics.dart';
import '../support/table_harness.dart';

void main() {
  group('mz material filter dialog field', () {
    testWidgets('the box follows the filter kind', (tester) async {
      await _pumpRow(tester);
      // Text, number and date: the decoration around the table's own box,
      // with the kind's hint; the date box has a range picker.
      expect(find.byType(InputDecorator), findsNWidgets(3));
      expect(find.byType(EditableText), findsNWidgets(3));
      expect(_decorator('Contains…'), findsOneWidget);
      expect(_decorator('=, <, >, a..b'), findsOneWidget);
      expect(_decorator('yyyy-mm-dd, a..b'), findsOneWidget);
      expect(find.byTooltip('Pick dates'), findsOneWidget);
      expect(find.byIcon(Icons.date_range), findsOneWidget);
      // Set and boolean: the Material boxes; none: no box.
      expect(find.byType(MzFilterSetInput), findsOneWidget);
      expect(find.byType(MzFilterBooleanInput), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('typed text reports after the typing delay', (tester) async {
      final changes = await _pumpRow(tester);
      final box = find.descendant(
        of: _decorator('Contains…'),
        matching: find.byType(EditableText),
      );
      await tester.enterText(box, 'os');
      await tester.pump(kMzFilterTypingDelay ~/ 2);
      expect(changes, isEmpty);
      // The hint goes with the first key.
      expect(
        tester.widget<InputDecorator>(_decorator('Contains…')).isEmpty,
        isFalse,
      );
      await tester.pump(kMzFilterTypingDelay);
      expect(changes.single.columnId, 'text');
      expect(changes.single.input.text, 'os');
    });

    testWidgets('text the app cannot read shows the error icon', (
      tester,
    ) async {
      await _pumpRow(
        tester,
        inputs: const {
          'date': MzColumnFilterInput(columnId: 'date', text: 'soon'),
        },
        invalid: {'date'},
      );
      // The error icon and date picker stay visible side-by-side so users
      // can recover from invalid typed dates with the picker.
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) => w is Tooltip && w.message == 'Invalid filter',
        ),
        findsOneWidget,
      );
      expect(find.byTooltip('Pick dates'), findsOneWidget);
    });

    testWidgets('the date picker reports the range it picks', (tester) async {
      final start = DateTime(2024, 3, 4);
      final end = DateTime(2024, 3, 9);
      final changes = await _pumpRow(
        tester,
        inputs: {
          'date': MzColumnFilterInput(columnId: 'date', min: start, max: end),
        },
      );
      await tester.tap(find.byTooltip('Pick dates'));
      await tester.pumpAndSettle();
      // The picker opens on the box's range; saving it reports it.
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final input = changes.single.input;
      expect(changes.single.columnId, 'date');
      expect(input.min, start);
      expect(input.max, end);
      expect(input.text, '2024-03-04..2024-03-09');
    });

    testWidgets(
      'date range picker populates filter box and clearing clears min/max',
      (tester) async {
        final start = DateTime(2024, 3, 4);
        final end = DateTime(2024, 3, 9);
        var inputs = <Object, MzColumnFilterInput>{
          'date': MzColumnFilterInput(columnId: 'date', min: start, max: end),
        };
        final changes = <MzFilterChange>[];
        tester.view
          ..physicalSize = const Size(1000, 400)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            builder: MzMaterialTableTheme.builder,
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => MzTable.builder(
                  rowCount: 2,
                  columns: [
                    MzColumn(
                      id: 'date',
                      title: 'Date',
                      width: const MzColumnWidth.fixed(200),
                      filterKind: MzFilterInputKind.date,
                      text: (i) => '2024-03-0${i + 4}',
                    ),
                  ],
                  filtering: MzTableFiltering(
                    inputs: inputs,
                    onChanged: (c) {
                      changes.add(c);
                      setState(() => inputs = c.applyTo(inputs));
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        // Box displays formatted range rather than appearing blank.
        final box = find.byType(EditableText);
        expect(
          tester.widget<EditableText>(box).controller.text,
          '2024-03-04..2024-03-09',
        );
        // Clearing the box clears min/max/text.
        await tester.enterText(box, '');
        await tester.pump(kMzFilterTypingDelay);
        expect(changes.last.input.isEmpty, isTrue);
        expect(inputs, isEmpty);
      },
    );

    testWidgets('the dialog reports as typed and closes on Enter', (
      tester,
    ) async {
      final reports = await _openBox(tester, MzFilterInputKind.text);
      expect(find.text('City'), findsOneWidget);
      // The box has the focus and the Material look.
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(InputDecorator),
        ),
        findsOneWidget,
      );
      await tester.enterText(find.byType(EditableText), 'r');
      await tester.pump();
      expect(reports.single.text, 'r');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('the dialog clears the filter or closes as it is', (
      tester,
    ) async {
      final reports = await _openBox(tester, MzFilterInputKind.boolean);
      expect(find.byType(MzFilterBooleanInput), findsOneWidget);
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(reports, isEmpty);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(reports.single.columnId, 'city');
      expect(reports.single.isEmpty, isTrue);
    });

    testWidgets('Escape closes the dialog; the date box picks a range in it', (
      tester,
    ) async {
      final reports = await _openBox(tester, MzFilterInputKind.date);
      await tester.tap(find.byTooltip('Pick dates'));
      await tester.pumpAndSettle();
      // Nothing picked: the range picker closes, the dialog stays.
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(reports, isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets(
      'mzShowMaterialFilterBox reverts edits on Escape and barrier dismiss',
      (tester) async {
        final reports = <MzColumnFilterInput>[];
        var current = const MzColumnFilterInput(columnId: 'city', text: 'Oslo');
        await tester.pumpWidget(
          MaterialApp(
            builder: MzMaterialTableTheme.builder,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => MzMaterialTableSlots.showFilterBox(
                    context,
                    MzColumnFilterField(
                      column: const MzColumn(id: 'city', title: 'City'),
                      kind: MzFilterInputKind.text,
                      input: current,
                      onChanged: (next) {
                        reports.add(next);
                        current = next;
                      },
                      values: () => null,
                      label: 'City filter',
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        );

        // 1. Escape after typing reverts back to initial input ('Oslo').
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(EditableText), 'Rome');
        await tester.pump();
        expect(current.text, 'Rome');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(current.text, 'Oslo');

        // 2. Barrier tap after typing also reverts back to initial input.
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(EditableText), 'Paris');
        await tester.pump();
        expect(current.text, 'Paris');
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(current.text, 'Oslo');

        // 3. Apply keeps the edit without reverting.
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(EditableText), 'Lima');
        await tester.pump();
        await tester.tap(find.text('Apply'));
        await tester.pumpAndSettle();
        expect(current.text, 'Lima');
      },
    );

    testWidgets(
      'filter box hints stay single-line and right-align with LTR bidi in RTL',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            builder: MzMaterialTableTheme.builder,
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(
                body: MzTable.builder(
                  rowCount: 1,
                  columns: [
                    MzColumn(
                      id: 'id',
                      title: 'ID',
                      width: const MzColumnWidth.fixed(100),
                      text: (_) => '1',
                    ),
                    MzColumn(
                      id: 'name',
                      title: 'Name',
                      width: const MzColumnWidth.fixed(120),
                      text: (_) => 'Ada',
                    ),
                  ],
                  filtering: MzTableFiltering(
                    onChanged: (_) {},
                    inputFor: (column) => column.id == 'id'
                        ? MzFilterInputKind.number
                        : MzFilterInputKind.text,
                  ),
                ),
              ),
            ),
          ),
        );
        final decorators = tester
            .widgetList<InputDecorator>(find.byType(InputDecorator))
            .toList();
        expect(decorators, hasLength(2));
        for (final d in decorators) {
          expect(d.textAlign, TextAlign.right);
          expect(d.decoration.hintMaxLines, 1);
          expect(d.decoration.hintTextDirection, TextDirection.ltr);
        }
      },
    );
  });

  group('mz material filter dialog inputs', () {
    testWidgets('the set box lists the values and reports the ticked ones', (
      tester,
    ) async {
      await withSemantics(tester, () async {
        final reports = await _pump(tester, MzFilterInputKind.set);
        expect(find.text('All'), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp('City filter')), findsOneWidget);
        await tester.tap(find.text('All'));
        await tester.pumpAndSettle();
        expect(find.text('Oslo'), findsOneWidget);
        expect(find.text('Rome'), findsOneWidget);
        // A null value is listed as the blanks.
        expect(find.text('(Blanks)'), findsOneWidget);
        await tester.tap(find.text('Rome'));
        await tester.pumpAndSettle();
        expect(reports.single.columnId, 'city');
        expect(reports.single.values, {'Oslo', null});
        // The menu stays open; the box names the count.
        expect(find.text('2 selected'), findsOneWidget);
        await tester.tap(find.text('Rome'));
        await tester.pumpAndSettle();
        // Every value ticked again: no filter.
        expect(reports.last.values, isNull);
      });
    });

    testWidgets('the all entry clears every value, then ticks them all', (
      tester,
    ) async {
      final reports = await _pump(tester, MzFilterInputKind.set);
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CheckboxMenuButton, 'All'));
      await tester.pumpAndSettle();
      expect(reports.last.values, isEmpty);
      await tester.tap(find.widgetWithText(CheckboxMenuButton, 'All'));
      await tester.pumpAndSettle();
      expect(reports.last.values, isNull);
    });

    testWidgets('a set box holding one value shows it', (tester) async {
      await _pump(tester, MzFilterInputKind.set, values: {'Oslo'});
      expect(find.text('Oslo'), findsOneWidget);
    });

    testWidgets('the boolean box reports any, yes or no', (tester) async {
      final reports = await _pump(tester, MzFilterInputKind.boolean);
      expect(find.text('All'), findsOneWidget);
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Yes').last);
      await tester.pumpAndSettle();
      expect(reports.last.values, {true});
      expect(find.text('Yes'), findsOneWidget);
      await tester.tap(find.text('Yes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('No').last);
      await tester.pumpAndSettle();
      expect(reports.last.values, {false});
      await tester.tap(find.text('No'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All').last);
      await tester.pumpAndSettle();
      expect(reports.last.values, isNull);
    });

    testWidgets('a boolean box holding no shows it', (tester) async {
      await _pump(tester, MzFilterInputKind.boolean, values: {false});
      expect(find.text('No'), findsOneWidget);
    });

    testWidgets(
      'MzFilterSetInput and MzFilterBooleanInput dismiss on horizontal '
      'wheel/programmatic scroll and vertical scroll without leaks',
      (tester) async {
        final vScroll = ScrollController();
        final hScroll = ScrollController();
        addTearDown(vScroll.dispose);
        addTearDown(hScroll.dispose);
        var inputs = const <Object, MzColumnFilterInput>{};

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: StatefulBuilder(
                  builder: (context, setState) => SizedBox(
                    width: 320,
                    height: 220,
                    child: MzMaterialTableTheme(
                      child: MzTable.builder(
                        rowCount: 30,
                        rowKey: (i) => i,
                        itemExtent: 36,
                        header: const MzTableHeader(pinned: false),
                        verticalDetails: ScrollableDetails.vertical(
                          controller: vScroll,
                        ),
                        horizontalDetails: ScrollableDetails.horizontal(
                          controller: hScroll,
                        ),
                        columns: [
                          MzColumn(
                            id: 'id',
                            title: 'ID',
                            pin: MzColumnPin.leading,
                            width: const MzColumnWidth.fixed(60),
                            text: (i) => '$i',
                          ),
                          MzColumn(
                            id: 'city',
                            title: 'City',
                            width: const MzColumnWidth.fixed(120),
                            filterKind: MzFilterInputKind.set,
                            text: (i) => const ['Oslo', 'Paris'][i % 2],
                          ),
                          MzColumn(
                            id: 'active',
                            title: 'Active',
                            width: const MzColumnWidth.fixed(120),
                            filterKind: MzFilterInputKind.boolean,
                            text: (i) => i.isEven ? 'true' : 'false',
                          ),
                          MzColumn(
                            id: 'notes',
                            title: 'Notes',
                            width: const MzColumnWidth.fixed(300),
                            text: (i) => 'Row $i',
                          ),
                        ],
                        filtering: MzTableFiltering(
                          inputs: inputs,
                          valuesFor: (col) =>
                              col.id == 'city' ? const ['Oslo', 'Paris'] : null,
                          onChanged: (change) =>
                              setState(() => inputs = change.applyTo(inputs)),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        // 1. MzFilterSetInput: programmatic horizontal scroll dismisses.
        await tester.tap(find.byType(MzFilterSetInput));
        await tester.pumpAndSettle();
        expect(find.text('Oslo'), findsOneWidget);
        hScroll.jumpTo(80);
        await tester.pumpAndSettle();
        expect(find.text('Oslo'), findsNothing);

        // 2. MzFilterSetInput: horizontal wheel scroll dismisses.
        hScroll.jumpTo(0);
        await tester.pumpAndSettle();
        await tester.tap(find.byType(MzFilterSetInput));
        await tester.pumpAndSettle();
        expect(find.text('Oslo'), findsOneWidget);
        await tester.sendEventToBinding(
          const PointerScrollEvent(
            position: Offset(280, 160),
            scrollDelta: Offset(60, 0),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Oslo'), findsNothing);

        // 3. MzFilterSetInput: vertical scroll dismisses.
        hScroll.jumpTo(0);
        await tester.pumpAndSettle();
        await tester.tap(find.byType(MzFilterSetInput));
        await tester.pumpAndSettle();
        expect(find.text('Oslo'), findsOneWidget);
        vScroll.jumpTo(120);
        await tester.pumpAndSettle();
        expect(find.text('Oslo'), findsNothing);

        // 4. MzFilterBooleanInput: programmatic horizontal scroll dismisses.
        vScroll.jumpTo(0);
        await tester.pumpAndSettle();
        await tester.tap(find.byType(MzFilterBooleanInput));
        await tester.pumpAndSettle();
        expect(find.text('Yes'), findsOneWidget);
        hScroll.jumpTo(80);
        await tester.pumpAndSettle();
        expect(find.text('Yes'), findsNothing);

        // 5. MzFilterBooleanInput: horizontal wheel scroll dismisses.
        hScroll.jumpTo(0);
        await tester.pumpAndSettle();
        await tester.tap(find.byType(MzFilterBooleanInput));
        await tester.pumpAndSettle();
        expect(find.text('Yes'), findsOneWidget);
        await tester.sendEventToBinding(
          const PointerScrollEvent(
            position: Offset(280, 160),
            scrollDelta: Offset(60, 0),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Yes'), findsNothing);

        // 6. MzFilterBooleanInput: vertical scroll dismisses.
        hScroll.jumpTo(0);
        await tester.pumpAndSettle();
        await tester.tap(find.byType(MzFilterBooleanInput));
        await tester.pumpAndSettle();
        expect(find.text('Yes'), findsOneWidget);
        vScroll.jumpTo(120);
        await tester.pumpAndSettle();
        expect(find.text('Yes'), findsNothing);

        // 7. Unmounting while menu is open detaches cleanly.
        vScroll.jumpTo(0);
        await tester.pumpAndSettle();
        await tester.tap(find.byType(MzFilterSetInput));
        await tester.pumpAndSettle();
        expect(find.text('Oslo'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('in the filter row: a set box reports, a text box stays the '
        "table's own", (tester) async {
      final changes = <MzFilterChange>[];
      await pumpApp(
        tester,
        MzTable.builder(
          rowCount: 3,
          columns: [
            MzColumn(id: 'name', title: 'Name', text: (i) => 'n$i'),
            MzColumn(id: 'city', title: 'City', text: (i) => 'c$i'),
          ],
          filtering: MzTableFiltering(
            onChanged: changes.add,
            inputFor: (column) => column.id == 'city'
                ? MzFilterInputKind.set
                : MzFilterInputKind.text,
            valuesFor: (column) => const ['Oslo', 'Rome'],
            inputBuilder: MzMaterialTableSlots.filterInput,
          ),
        ),
      );
      expect(find.byType(EditableText), findsOneWidget, reason: 'the name box');
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rome'));
      await tester.pumpAndSettle();
      expect(changes.single.columnId, 'city');
      expect(changes.single.input.values, {'Oslo'});
    });

    testWidgets(
      'MzMaterialTableTheme wires set and boolean boxes into MzFilterRow '
      'by default',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            builder: MzMaterialTableTheme.builder,
            home: Scaffold(
              body: MzTable.builder(
                rowCount: 2,
                columns: [
                  MzColumn(id: 'city', title: 'City', text: (i) => 'c$i'),
                  MzColumn(id: 'active', title: 'Active', text: (i) => '$i'),
                ],
                filtering: MzTableFiltering(
                  onChanged: (_) {},
                  inputFor: (column) => column.id == 'city'
                      ? MzFilterInputKind.set
                      : MzFilterInputKind.boolean,
                  valuesFor: (_) => const ['Oslo', 'Rome'],
                ),
              ),
            ),
          ),
        );
        expect(find.text('All'), findsNWidgets(2));
      },
    );

    for (final width in [10.0, 24.0, 34.0]) {
      testWidgets('set and boolean filter inputs clip without overflow at '
          '$width px', (tester) async {
        await pumpTable(
          tester,
          MzTableSlots(
            filterInputBuilder: MzMaterialTableSlots.filterInput,
            child: MzTable.builder(
              rowCount: 2,
              columns: [
                MzColumn(
                  id: 'city',
                  title: 'City',
                  width: MzColumnWidth.fixed(width),
                  filterKind: MzFilterInputKind.set,
                ),
                MzColumn(
                  id: 'active',
                  title: 'Active',
                  width: MzColumnWidth.fixed(width),
                  filterKind: MzFilterInputKind.boolean,
                ),
              ],
              filtering: MzTableFiltering(
                onChanged: (_) {},
                valuesFor: (_) => const ['Oslo', 'Rome'],
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets(
      'MzFilterSetInput formats values with column.format & handles empty '
      'values cleanly; MzFilterBooleanInput ignores non-bool values (#60)',
      (tester) async {
        final changes = <MzFilterChange>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 600,
                height: 300,
                child: MzMaterialTableTheme(
                  child: MzTable.builder(
                    rowCount: 1,
                    columns: [
                      MzColumn(
                        id: 'setFmt',
                        title: 'SetFmt',
                        width: const MzColumnWidth.fixed(160),
                        filterKind: MzFilterInputKind.set,
                        format: (v) => 'FMT:$v',
                        text: (_) => 'a',
                      ),
                      MzColumn(
                        id: 'setEmpty',
                        title: 'SetEmpty',
                        width: const MzColumnWidth.fixed(160),
                        filterKind: MzFilterInputKind.set,
                        text: (_) => 'b',
                      ),
                      MzColumn(
                        id: 'boolCol',
                        title: 'BoolCol',
                        width: const MzColumnWidth.fixed(160),
                        filterKind: MzFilterInputKind.boolean,
                        text: (_) => 'true',
                      ),
                    ],
                    filtering: MzTableFiltering(
                      inputs: const {
                        'boolCol': MzColumnFilterInput(
                          columnId: 'boolCol',
                          values: {'not-a-bool'},
                        ),
                      },
                      valuesFor: (col) => switch (col.id) {
                        'setFmt' => const ['Oslo', 'Rome'],
                        'setEmpty' => const [],
                        _ => null,
                      },
                      onChanged: changes.add,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // Tap setFmt box -> dropdown shows formatted labels.
        await tester.tap(find.text('All').first);
        await tester.pumpAndSettle();
        expect(find.text('FMT:Oslo'), findsOneWidget);
        expect(find.text('FMT:Rome'), findsOneWidget);
        // Close menu.
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();
        // Tap setEmpty box -> All is disabled and unchecked.
        await tester.tap(find.text('All').at(1));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'value filter dialog updates entryExtent when textScaler changes',
      (tester) async {
        var scale = 1.0;
        late StateSetter rebuild;
        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MaterialApp(
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(scale)),
                  child: MzMaterialTableTheme.builder(context, child),
                ),
                home: Scaffold(
                  body: SizedBox(
                    width: 400,
                    height: 400,
                    child: MzTable.builder(
                      rowCount: 3,
                      columns: [
                        MzColumn(
                          id: 'city',
                          title: 'City',
                          width: const MzColumnWidth.fixed(160),
                          text: (i) => const ['Oslo', 'Rome', 'Lima'][i],
                        ),
                      ],
                      columnMenu: const MzColumnMenu(
                        filterDialog: true,
                        checklist: MzValueChecklist(),
                      ),
                      filtering: MzTableFiltering(
                        filterRow: false,
                        onChanged: (_) {},
                        countsFor: (_) => const {
                          'Oslo': 1,
                          'Rome': 1,
                          'Lima': 1,
                        },
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        );
        await tester.tapAt(
          tester.getTopLeft(headerRow()) + const Offset(50, 20),
          buttons: kSecondaryButton,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Filter…'));
        await tester.pumpAndSettle();
        expect(find.text('Oslo'), findsOneWidget);
        final layoutBox = tester.allRenderObjects.firstWhere(
          (r) => r.runtimeType.toString() == '_RenderMzValueFilterLayout',
        );
        final before = (layoutBox as dynamic).entryExtent as double;
        rebuild(() => scale = 2.0);
        await tester.pumpAndSettle();
        final after = (layoutBox as dynamic).entryExtent as double;
        expect(after, greaterThan(before));
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'date range picker does not overflow on narrow phone at 1.5x textScale',
      (tester) async {
        tester.view.physicalSize = const Size(440, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.5)),
              child: MzMaterialTableTheme.builder(context, child),
            ),
            home: Scaffold(
              body: SizedBox(
                width: 390,
                height: 400,
                child: MzTable.builder(
                  rowCount: 3,
                  columns: [
                    MzColumn(
                      id: 'joined',
                      title: 'Joined',
                      type: MzColumnType.date(
                        value: (i) => DateTime(2026, 1, i + 1),
                      ),
                      width: const MzColumnWidth.fixed(180),
                    ),
                  ],
                  filtering: MzTableFiltering(onChanged: (_) {}),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Pick dates'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(find.byIcon(Icons.close));
        await tester.pumpAndSettle();
      },
    );
  });
}

const Map<String, MzFilterInputKind> _kinds = {
  'none': MzFilterInputKind.none,
  'text': MzFilterInputKind.text,
  'number': MzFilterInputKind.number,
  'date': MzFilterInputKind.date,
  'set': MzFilterInputKind.set,
  'bool': MzFilterInputKind.boolean,
};

Future<List<MzFilterChange>> _pumpRow(
  WidgetTester tester, {
  Map<Object, MzColumnFilterInput> inputs = const {},
  Set<Object> invalid = const {},
}) async {
  final changes = <MzFilterChange>[];
  tester.view
    ..physicalSize = const Size(1000, 400)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      builder: MzMaterialTableTheme.builder,
      home: Scaffold(
        body: MzTable.builder(
          rowCount: 3,
          columns: [
            for (final id in _kinds.keys)
              MzColumn(
                id: id,
                title: id,
                width: const MzColumnWidth.fixed(160),
                text: (i) => '$id$i',
              ),
          ],
          filtering: MzTableFiltering(
            onChanged: changes.add,
            inputs: inputs,
            invalid: invalid,
            inputFor: (column) => _kinds[column.id]!,
            valuesFor: (column) => const ['Oslo'],
            inputBuilder: MzMaterialTableSlots.filterInput,
          ),
        ),
      ),
    ),
  );
  return changes;
}

Finder _decorator(String hint) =>
    find.ancestor(of: find.text(hint), matching: find.byType(InputDecorator));

Future<List<MzColumnFilterInput>> _openBox(
  WidgetTester tester,
  MzFilterInputKind kind,
) async {
  final reports = <MzColumnFilterInput>[];
  await tester.pumpWidget(
    MaterialApp(
      builder: MzMaterialTableTheme.builder,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => MzMaterialTableSlots.showFilterBox(
              context,
              MzColumnFilterField(
                column: const MzColumn(id: 'city', title: 'City'),
                kind: kind,
                input: null,
                onChanged: reports.add,
                values: () => const ['Oslo'],
                label: 'City filter',
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return reports;
}

// --- Helpers from mz_material_filter_dialog_inputs_test.dart ---
const _column = MzColumn(id: 'city');

Future<List<MzColumnFilterInput>> _pump(
  WidgetTester tester,
  MzFilterInputKind kind, {
  Set<Object?>? values,
}) async {
  final reports = <MzColumnFilterInput>[];
  var input = values == null
      ? null
      : MzColumnFilterInput(columnId: 'city', values: values);
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: Center(
          child: SizedBox(
            width: 200,
            height: 40,
            child: StatefulBuilder(
              builder: (context, setState) => MzMaterialTableSlots.filterInput(
                context,
                MzColumnFilterField(
                  column: _column,
                  kind: kind,
                  input: input,
                  onChanged: (next) {
                    reports.add(next);
                    setState(() => input = next.isEmpty ? null : next);
                  },
                  values: () => const ['Oslo', 'Rome', null],
                  label: 'City filter',
                ),
              )!,
            ),
          ),
        ),
      ),
    ),
  );
  return reports;
}
