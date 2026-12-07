import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/filtering/mz_plain_filter_inputs.dart';

void main() {
  group('pure-widgets set and boolean filter boxes (zero Material)', () {
    testWidgets('render and cycle cleanly in a bare Directionality without '
        'MzMaterialTableTheme or Overlay', (tester) async {
      var inputs = const <Object, MzColumnFilterInput>{};
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: StatefulBuilder(
            builder: (context, setState) => SizedBox(
              width: 480,
              height: 260,
              child: MzTable.builder(
                rowCount: 3,
                rowKey: (i) => i,
                itemExtent: 36,
                columns: [
                  MzColumn(
                    id: 'city',
                    title: 'City',
                    width: const MzColumnWidth.fixed(180),
                    filterKind: MzFilterInputKind.set,
                    text: (i) => const ['Oslo', 'Paris', 'Rome'][i],
                  ),
                  MzColumn(
                    id: 'active',
                    title: 'Active',
                    width: const MzColumnWidth.fixed(180),
                    filterKind: MzFilterInputKind.boolean,
                    text: (i) => i.isEven ? 'Yes' : 'No',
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
      );

      // Neither filter cell is blank: both render their pure-widgets box.
      expect(find.byType(MzPlainSetFilterBox), findsOneWidget);
      expect(find.byType(MzPlainBooleanFilterBox), findsOneWidget);
      expect(find.text('All'), findsNWidgets(2));

      // Tapping boolean cycles All -> Yes -> No -> All without an Overlay.
      await tester.tap(find.byType(MzPlainBooleanFilterBox));
      await tester.pump();
      expect(inputs['active']?.values, const {true});
      expect(find.text('Yes'), findsWidgets);

      // Keyboard Space activates the focused boolean box.
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(inputs['active']?.values, const {false});

      // Keyboard Enter cycles back to All (clears filter).
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(inputs['active'], isNull);

      // Tapping set filter cycles values cleanly without an Overlay.
      await tester.tap(find.byType(MzPlainSetFilterBox));
      await tester.pump();
      expect(inputs['city']?.values, const {'Oslo'});

      await tester.tap(find.byType(MzPlainSetFilterBox));
      await tester.pump();
      expect(inputs['city']?.values, const {'Paris'});

      await tester.tap(find.byType(MzPlainSetFilterBox));
      await tester.pump();
      expect(inputs['city'], isNull);
    });

    testWidgets(
      'open token-styled popups in a pure Directionality + Overlay app '
      'without MzMaterialTableTheme',
      (tester) async {
        var inputs = const <Object, MzColumnFilterInput>{};
        final entry = OverlayEntry(
          builder: (_) => Align(
            alignment: Alignment.topLeft,
            child: StatefulBuilder(
              builder: (context, setState) => SizedBox(
                width: 480,
                height: 300,
                child: MzTable.builder(
                  rowCount: 3,
                  rowKey: (i) => i,
                  itemExtent: 36,
                  columns: [
                    MzColumn(
                      id: 'city',
                      title: 'City',
                      width: const MzColumnWidth.fixed(180),
                      filterKind: MzFilterInputKind.set,
                      text: (i) => const ['Oslo', 'Paris', ''][i],
                    ),
                    MzColumn(
                      id: 'active',
                      title: 'Active',
                      width: const MzColumnWidth.fixed(180),
                      filterKind: MzFilterInputKind.boolean,
                      text: (i) => i.isEven ? 'Yes' : 'No',
                    ),
                  ],
                  filtering: MzTableFiltering(
                    inputs: inputs,
                    valuesFor: (col) =>
                        col.id == 'city' ? const ['Oslo', 'Paris', null] : null,
                    onChanged: (change) =>
                        setState(() => inputs = change.applyTo(inputs)),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Overlay(initialEntries: [entry]),
          ),
        );

        // 1. Boolean popup: tap opens All / Yes / No, tapping No applies and
        // closes.
        await tester.tap(find.byType(MzPlainBooleanFilterBox));
        await tester.pump();
        expect(find.text('Yes'), findsOneWidget);
        expect(find.text('No'), findsOneWidget);

        await tester.tap(find.text('No'));
        await tester.pump();
        expect(inputs['active']?.values, const {false});
        // Popup closed; trigger shows "No".
        expect(find.text('Yes'), findsNothing);
        expect(find.text('No'), findsOneWidget);

        // Keyboard Enter opens popup, Escape dismisses it cleanly.
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(find.text('Yes'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(find.text('Yes'), findsNothing);

        // 2. Set popup: tap opens multi-select checklist with Blanks.
        await tester.tap(find.byType(MzPlainSetFilterBox));
        await tester.pump();
        expect(find.text('Oslo'), findsOneWidget);
        expect(find.text('Paris'), findsOneWidget);
        expect(find.text('(Blanks)'), findsOneWidget);

        // Unchecking Oslo keeps Paris and null (popup stays open for multi).
        await tester.tap(find.text('Oslo'));
        await tester.pump();
        expect(inputs['city']?.values, const {'Paris', null});
        expect(find.text('2 selected'), findsOneWidget);
        expect(find.text('Paris'), findsOneWidget);

        // Unchecking Paris leaves only null -> label shows (Blanks).
        await tester.tap(find.text('Paris'));
        await tester.pump();
        expect(inputs['city']?.values, const {null});

        // Tapping indeterminate All selects all (null), tapping checked All
        // clears to empty set, tapping unchecked All restores all (null).
        await tester.tap(find.text('All').last);
        await tester.pump();
        expect(inputs['city'], isNull);

        await tester.tap(find.text('All').last);
        await tester.pump();
        expect(inputs['city']?.values, isEmpty);

        await tester.tap(find.text('All').last);
        await tester.pump();
        expect(inputs['city'], isNull);

        // Escape closes set popup.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(find.text('(Blanks)'), findsNothing);

        entry.remove();
        await tester.pump();
        entry.dispose();
      },
    );

    testWidgets('works in CupertinoApp Light, Dark, and RTL without Material', (
      tester,
    ) async {
      for (final (brightness, direction) in const [
        (Brightness.light, TextDirection.ltr),
        (Brightness.dark, TextDirection.rtl),
      ]) {
        var inputs = const <Object, MzColumnFilterInput>{};
        await tester.pumpWidget(
          CupertinoApp(
            theme: CupertinoThemeData(brightness: brightness),
            home: Directionality(
              textDirection: direction,
              child: StatefulBuilder(
                builder: (context, setState) => SizedBox(
                  width: 480,
                  height: 300,
                  child: MzTable.builder(
                    rowCount: 2,
                    rowKey: (i) => i,
                    itemExtent: 36,
                    columns: [
                      MzColumn(
                        id: 'tag',
                        title: 'Tag',
                        width: const MzColumnWidth.fixed(180),
                        filterKind: MzFilterInputKind.set,
                        text: (i) => i == 0 ? 'Alpha' : 'Beta',
                      ),
                      MzColumn(
                        id: 'ok',
                        title: 'OK',
                        width: const MzColumnWidth.fixed(180),
                        filterKind: MzFilterInputKind.boolean,
                        text: (i) => i == 0 ? 'true' : 'false',
                      ),
                    ],
                    filtering: MzTableFiltering(
                      inputs: inputs,
                      valuesFor: (col) =>
                          col.id == 'tag' ? const ['Alpha', 'Beta'] : null,
                      onChanged: (change) =>
                          setState(() => inputs = change.applyTo(inputs)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        expect(find.byType(MzPlainSetFilterBox), findsOneWidget);
        expect(find.byType(MzPlainBooleanFilterBox), findsOneWidget);

        await tester.tap(find.byType(MzPlainBooleanFilterBox));
        await tester.pump();
        await tester.tap(find.text('Yes'));
        await tester.pump();
        expect(inputs['ok']?.values, const {true});

        await tester.tap(find.byType(MzPlainSetFilterBox));
        await tester.pump();
        await tester.tap(find.text('Alpha'));
        await tester.pump();
        expect(inputs['tag']?.values, const {'Beta'});

        // Dismiss popup before switching theme/direction.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
      }
    });

    testWidgets(
      'keyboard navigation inside MzTable with MzTableNavigation.cells() '
      'moves across popup options without escaping into the table',
      (tester) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        var inputs = const <Object, MzColumnFilterInput>{};
        await tester.pumpWidget(
          CupertinoApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: StatefulBuilder(
                builder: (context, setState) => SizedBox(
                  width: 520,
                  height: 320,
                  child: MzTable.builder(
                    rowCount: 4,
                    rowKey: (i) => i,
                    itemExtent: 36,
                    controller: controller,
                    navigation: const MzTableNavigation.cells(),
                    columns: [
                      MzColumn(
                        id: 'city',
                        title: 'City',
                        width: const MzColumnWidth.fixed(180),
                        filterKind: MzFilterInputKind.set,
                        text: (i) => const ['Oslo', 'Paris', 'Rome', 'Oslo'][i],
                      ),
                      MzColumn(
                        id: 'active',
                        title: 'Active',
                        width: const MzColumnWidth.fixed(180),
                        filterKind: MzFilterInputKind.boolean,
                        text: (i) => i.isEven ? 'Yes' : 'No',
                      ),
                    ],
                    filtering: MzTableFiltering(
                      inputs: inputs,
                      valuesFor: (col) => col.id == 'city'
                          ? const ['Oslo', 'Paris', 'Rome']
                          : null,
                      onChanged: (change) =>
                          setState(() => inputs = change.applyTo(inputs)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        // Focus the boolean filter box and open it with Enter.
        final boolFocus = Focus.of(
          tester.element(
            find.descendant(
              of: find.byType(MzPlainBooleanFilterBox),
              matching: find.byType(MouseRegion),
            ),
          ),
        )..requestFocus();
        await tester.pump();
        expect(boolFocus.hasPrimaryFocus, isTrue);

        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(find.text('Yes'), findsOneWidget);
        expect(find.text('No'), findsOneWidget);

        // ArrowLeft and ArrowRight must be swallowed (never steal focus to
        // adjacent filter cell 'city').
        final initialOption = FocusManager.instance.primaryFocus;
        expect(initialOption, isNot(boolFocus));
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pump();
        expect(FocusManager.instance.primaryFocus, same(initialOption));
        expect(find.text('Yes'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(FocusManager.instance.primaryFocus, same(initialOption));

        // ArrowDown moves focus from All -> Yes (does not jump to body row 0).
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(controller.cursor.value, isNull);
        final yesOption = FocusManager.instance.primaryFocus;
        expect(yesOption, isNot(initialOption));

        // Tab moves from Yes -> No (not trapped by MzTableTraversalPolicy).
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final noOption = FocusManager.instance.primaryFocus;
        expect(noOption, isNot(yesOption));
        expect(noOption, isNot(initialOption));

        // Shift+Tab moves back from No -> Yes.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
        expect(FocusManager.instance.primaryFocus, same(yesOption));

        // ArrowUp moves back from Yes -> All (does not jump to header cell).
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump();
        expect(FocusManager.instance.primaryFocus, same(initialOption));

        // End jumps to No, Home jumps to All.
        await tester.sendKeyEvent(LogicalKeyboardKey.end);
        await tester.pump();
        expect(FocusManager.instance.primaryFocus, same(noOption));
        await tester.sendKeyEvent(LogicalKeyboardKey.home);
        await tester.pump();
        expect(FocusManager.instance.primaryFocus, same(initialOption));

        // ArrowDown -> Yes, then Space activates Yes, closes popup, and
        // returns focus to the boolean filter trigger.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(inputs['active']?.values, const {true});
        expect(find.text('No'), findsNothing);
        expect(boolFocus.hasPrimaryFocus, isTrue);

        // Space opens popup again; Escape closes and returns focus to trigger.
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(find.text('No'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(find.text('No'), findsNothing);
        expect(boolFocus.hasPrimaryFocus, isTrue);

        // Now verify set filter popup keyboard navigation & toggling.
        final setFocus = Focus.of(
          tester.element(
            find.descendant(
              of: find.byType(MzPlainSetFilterBox),
              matching: find.byType(MouseRegion),
            ),
          ),
        )..requestFocus();
        await tester.pump();

        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(find.text('Oslo'), findsOneWidget);
        expect(find.text('Paris'), findsOneWidget);
        expect(find.text('Rome'), findsOneWidget);

        // ArrowDown from All -> Oslo, Space unchecks Oslo, popup stays open.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(inputs['city']?.values, const {'Paris', 'Rome'});
        expect(find.text('Rome'), findsOneWidget);

        // Tab -> Paris, Enter unchecks Paris -> only Rome remains.
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(inputs['city']?.values, const {'Rome'});
        expect(controller.cursor.value, isNull);

        // ArrowRight swallowed; Escape closes and refocuses set trigger.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(find.text('Oslo'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(find.text('Oslo'), findsNothing);
        expect(setFocus.hasPrimaryFocus, isTrue);
      },
    );

    testWidgets('dismisses open boolean and set popups cleanly on vertical and '
        'horizontal table scroll and disposes without leaks', (tester) async {
      final vScroll = ScrollController();
      final hScroll = ScrollController();
      addTearDown(vScroll.dispose);
      addTearDown(hScroll.dispose);
      var inputs = const <Object, MzColumnFilterInput>{};

      await tester.pumpWidget(
        CupertinoApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: StatefulBuilder(
              builder: (context, setState) => SizedBox(
                width: 320,
                height: 220,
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
                      id: 'pinned',
                      title: 'ID',
                      pin: MzColumnPin.leading,
                      width: const MzColumnWidth.fixed(60),
                      text: (i) => '$i',
                    ),
                    MzColumn(
                      id: 'active',
                      title: 'Active',
                      width: const MzColumnWidth.fixed(130),
                      filterKind: MzFilterInputKind.boolean,
                      text: (i) => i.isEven ? 'true' : 'false',
                    ),
                    MzColumn(
                      id: 'city',
                      title: 'City',
                      width: const MzColumnWidth.fixed(130),
                      filterKind: MzFilterInputKind.set,
                      text: (i) => const ['Oslo', 'Paris'][i % 2],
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
      );

      // 1. Vertical scroll (unpinned header) dismisses open boolean popup.
      await tester.tap(find.byType(MzPlainBooleanFilterBox));
      await tester.pump();
      expect(find.text('Yes'), findsOneWidget);
      vScroll.jumpTo(120);
      await tester.pump();
      expect(find.text('Yes'), findsNothing);

      // Scroll back to top and repeat for set popup.
      vScroll.jumpTo(0);
      await tester.pump();
      await tester.tap(find.byType(MzPlainSetFilterBox));
      await tester.pump();
      expect(find.text('Oslo'), findsOneWidget);
      vScroll.jumpTo(120);
      await tester.pump();
      expect(find.text('Oslo'), findsNothing);

      // 2. Horizontal scroll (body scrolling past pinned column) dismisses
      // both boolean and set popups cleanly.
      vScroll.jumpTo(0);
      await tester.pump();
      await tester.tap(find.byType(MzPlainBooleanFilterBox));
      await tester.pump();
      expect(find.text('Yes'), findsOneWidget);
      hScroll.jumpTo(80);
      await tester.pump();
      expect(find.text('Yes'), findsNothing);

      hScroll.jumpTo(0);
      await tester.pump();
      await tester.tap(find.byType(MzPlainSetFilterBox));
      await tester.pump();
      expect(find.text('Oslo'), findsOneWidget);
      hScroll.jumpTo(80);
      await tester.pump();
      expect(find.text('Oslo'), findsNothing);

      // 3. Unmounting table while popup is open detaches scroll listeners
      // cleanly without hitting disposed ScrollPositions.
      hScroll.jumpTo(0);
      await tester.pump();
      await tester.tap(find.byType(MzPlainBooleanFilterBox));
      await tester.pump();
      expect(find.text('Yes'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'dismisses open boolean and set popups immediately on outside pointer '
      'drag and toggles closed on trigger tap',
      (tester) async {
        var inputs = const <Object, MzColumnFilterInput>{};
        await tester.pumpWidget(
          CupertinoApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: StatefulBuilder(
                builder: (context, setState) => SizedBox(
                  width: 480,
                  height: 300,
                  child: MzTable.builder(
                    rowCount: 3,
                    rowKey: (i) => i,
                    itemExtent: 36,
                    columns: [
                      MzColumn(
                        id: 'active',
                        title: 'Active',
                        width: const MzColumnWidth.fixed(160),
                        filterKind: MzFilterInputKind.boolean,
                        text: (i) => i.isEven ? 'true' : 'false',
                      ),
                      MzColumn(
                        id: 'city',
                        title: 'City',
                        width: const MzColumnWidth.fixed(160),
                        filterKind: MzFilterInputKind.set,
                        text: (i) => const ['Oslo', 'Paris', 'Rome'][i],
                      ),
                    ],
                    filtering: MzTableFiltering(
                      inputs: inputs,
                      valuesFor: (col) => col.id == 'city'
                          ? const ['Oslo', 'Paris', 'Rome']
                          : null,
                      onChanged: (change) =>
                          setState(() => inputs = change.applyTo(inputs)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        // 1. Boolean popup dismisses immediately during an outside drag.
        await tester.tap(find.byType(MzPlainBooleanFilterBox));
        await tester.pump();
        expect(find.text('Yes'), findsOneWidget);
        final boolDrag = await tester.startGesture(const Offset(420, 260));
        await tester.pump();
        expect(find.text('Yes'), findsNothing);
        await boolDrag.moveBy(const Offset(-40, 0));
        await tester.pump();
        expect(find.text('Yes'), findsNothing);
        await boolDrag.up();
        await tester.pump();

        // 2. Set popup dismisses immediately during an outside drag.
        await tester.tap(find.byType(MzPlainSetFilterBox));
        await tester.pump();
        expect(find.text('Oslo'), findsOneWidget);
        final setDrag = await tester.startGesture(const Offset(420, 260));
        await tester.pump();
        expect(find.text('Oslo'), findsNothing);
        await setDrag.moveBy(const Offset(-40, 0));
        await tester.pump();
        expect(find.text('Oslo'), findsNothing);
        await setDrag.up();
        await tester.pump();

        // 3. Tapping the trigger itself while open toggles it closed cleanly.
        await tester.tap(find.byType(MzPlainBooleanFilterBox));
        await tester.pump();
        expect(find.text('Yes'), findsOneWidget);
        await tester.tap(find.byType(MzPlainBooleanFilterBox));
        await tester.pump();
        expect(find.text('Yes'), findsNothing);
      },
    );
  });
}
