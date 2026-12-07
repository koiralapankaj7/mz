import 'dart:ui' show Tristate;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/filtering/mz_typed_filter_box.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';

import '../support/table_harness.dart';

class _App extends ChangeNotifier {
  Map<Object, MzColumnFilterInput> value = const {};
  Set<Object> invalid = const {};

  MzColumnFilterInput? operator [](Object id) => value[id];

  MzTableFiltering get filtering => MzTableFiltering(
    inputs: value,
    invalid: invalid,
    inputFor: (column) =>
        column.id == 'age' ? MzFilterInputKind.number : MzFilterInputKind.text,
    onChanged: (change) {
      value = change.applyTo(value);
      // The app's parser refuses ">x".
      invalid = {
        for (final MapEntry(:key, :value) in value.entries)
          if (value.text == '>x') key,
      };
      notifyListeners();
    },
  );

  void set(Map<Object, MzColumnFilterInput> inputs) {
    value = inputs;
    notifyListeners();
  }
}

void main() {
  group('mz_typed_filter_box_test', () {
    late _App app;
    setUp(() => app = _App());
    tearDown(() => app.dispose());

    Future<void> pump(
      WidgetTester tester, {
      MzTableController? controller,
      TextDirection direction = TextDirection.ltr,
    }) => pumpTable(
      tester,
      ListenableBuilder(
        listenable: app,
        builder: (context, _) => MzTable.builder(
          rowCount: people.length,
          rowKey: (i) => people[i].id,
          columns: personColumns(),
          controller: controller,
          filtering: app.filtering,
        ),
      ),
      direction: direction,
    );

    Finder box(int i) => find.byType(EditableText).at(i);

    testWidgets('text input applies a debounced contains filter', (
      tester,
    ) async {
      await pump(tester);
      await tester.enterText(box(0), 'gr');
      await tester.pump(const Duration(milliseconds: 100));
      expect(app['name'], isNull);
      await tester.pump(kMzFilterTypingDelay);
      expect(
        app['name'],
        const MzColumnFilterInput(columnId: 'name', text: 'gr'),
      );

      // Cleared elsewhere: the field follows.
      app.set(const {});
      await tester.pump();
      expect(tester.widget<EditableText>(box(0)).controller.text, '');
    });

    testWidgets('number input reports comparisons as typed', (tester) async {
      await pump(tester);
      await tester.enterText(box(2), '>30');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      // Reported as typed: the app parses it (mz_collection's
      // ValueFilterParser: value_filter_test.dart).
      expect(
        app['age'],
        const MzColumnFilterInput(columnId: 'age', text: '>30'),
      );
      // A number keyboard.
      expect(
        tester.widget<EditableText>(box(2)).keyboardType,
        const TextInputType.numberWithOptions(decimal: true, signed: true),
      );
    });

    testWidgets('an invalid filter shows in the error colour', (tester) async {
      await pump(tester);
      final before = tester.widget<EditableText>(box(2)).style.color;
      await tester.enterText(box(2), '>x');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      final after = tester.widget<EditableText>(box(2)).style.color;
      expect(after, isNot(before));
    });

    testWidgets('an invalid filter is told to screen readers', (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(tester);
      await tester.enterText(box(2), '>x');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(
        tester.getSemantics(find.byType(MzTypedFilterBox).at(2)),
        isSemantics(
          // The field keeps its focus.
          isFocused: true,
          label: 'Filter Age',
          hint: 'Invalid filter',
          validationResult: SemanticsValidationResult.invalid,
        ),
      );
      semantics.dispose();
    });

    testWidgets('a typed filter that does not parse keeps the focus', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(box(2));
      await tester.enterText(box(2), '>x');
      await tester.pump(kMzFilterTypingDelay);
      expect(app.invalid, {'age'});
      expect(tester.widget<EditableText>(box(2)).focusNode.hasFocus, isTrue);
      await tester.enterText(box(2), '>3');
      await tester.pump(kMzFilterTypingDelay);
      expect(app.invalid, isEmpty);
      expect(tester.widget<EditableText>(box(2)).focusNode.hasFocus, isTrue);
      expect(tester.widget<EditableText>(box(2)).controller.text, '>3');
    });

    testWidgets('a screen reader can enter the plain filter box', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pump(tester);
      final node = tester.getSemantics(
        find
            .descendant(
              of: find.byType(MzTypedFilterBox).first,
              matching: find.byType(EditableText),
            )
            .first,
      );
      final data = node.getSemanticsData();
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      expect(data.hasAction(SemanticsAction.focus), isTrue);
      node.owner!.performAction(node.id, SemanticsAction.tap);
      await tester.pump();
      expect(tester.widget<EditableText>(box(0)).focusNode.hasFocus, isTrue);
      semantics.dispose();
    });

    group('hints in their own direction', () {
      TextDirection? hintDirection(WidgetTester tester, String hint) =>
          tester.widget<Text>(find.text(hint).first).textDirection;

      testWidgets('an English hint reads left to right in an RTL table', (
        tester,
      ) async {
        await pump(tester, direction: TextDirection.rtl);
        // "Contains…", not "…Contains".
        expect(hintDirection(tester, 'Contains…'), TextDirection.ltr);
        expect(hintDirection(tester, '=, <, >, a..b'), TextDirection.ltr);
      });

      test('mzTextDirectionOf takes the first strong letter', () {
        expect(mzTextDirectionOf('Contains…'), TextDirection.ltr);
        expect(mzTextDirectionOf('…, 12 שלום abc'), TextDirection.rtl);
        expect(mzTextDirectionOf('= 3, < 4 بحث'), TextDirection.rtl);
        expect(mzTextDirectionOf('Ünïcode'), TextDirection.ltr);
        expect(mzTextDirectionOf('検索…'), TextDirection.ltr);
        expect(mzTextDirectionOf('12, …'), isNull);
        expect(mzTextDirectionOf(''), isNull);
      });
    });

    testWidgets('the hint shows while the box is empty', (tester) async {
      await pump(tester);
      expect(find.text('Contains…'), findsNWidgets(2));
      await tester.enterText(box(0), 'a');
      await tester.pump();
      expect(find.text('Contains…'), findsOneWidget);
    });

    testWidgets('unsent filter text of a table that goes for good is not '
        'reported', (tester) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      final shown = ValueNotifier(true);
      addTearDown(shown.dispose);
      await pumpTable(
        tester,
        ListenableBuilder(
          listenable: Listenable.merge([shown, app]),
          builder: (context, _) => shown.value
              ? MzTable.builder(
                  rowCount: 1,
                  rowKey: (i) => i,
                  columns: personColumns(),
                  controller: controller,
                  filtering: app.filtering,
                )
              : const SizedBox(),
        ),
      );
      await tester.enterText(box(1), 'x1');
      await tester.pump(const Duration(milliseconds: 16));
      shown.value = false;
      await tester.pump();
      await tester.pumpAndSettle(const Duration(milliseconds: 500));
      expect(app['city'], isNull);
      // The draft keeps the text (screen state, the app's controller); a
      // later table over the controller shows it and reports it.
      expect(controller.filterDraft('city').text, 'x1');
      shown.value = true;
      await tester.pump();
      expect(tester.widget<EditableText>(box(1)).controller.text, 'x1');
      // Mounting is not input: nothing is reported.
      await tester.pump(kMzFilterTypingDelay * 2);
      expect(app['city'], isNull);
      // The user's Enter reports it.
      await tester.showKeyboard(box(1));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(
        app['city'],
        const MzColumnFilterInput(columnId: 'city', text: 'x1'),
      );
    });

    testWidgets('text code puts in a draft is not reported as the box mounts '
        '(audit 7, C7-6)', (tester) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      final changes = <MzFilterChange>[];
      // Code fills the box's draft before the table shows (a restored view).
      controller.filterDraft('a').text = 'from code';
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 5,
          rowKey: (i) => i,
          controller: controller,
          itemExtent: 30,
          columns: [
            MzColumn(
              id: 'a',
              width: const MzColumnWidth.fixed(150),
              filterKind: MzFilterInputKind.text,
              text: (i) => 'a$i',
            ),
          ],
          filtering: MzTableFiltering(onChanged: changes.add),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(changes, isEmpty, reason: 'no user input happened');
      // Text code sets while the box shows is not reported either.
      controller.filterDraft('a').text = 'again';
      await tester.pump(const Duration(seconds: 1));
      expect(changes, isEmpty);
      // The user's key is.
      await tester.enterText(box(0), 'typed');
      await tester.pump(kMzFilterTypingDelay);
      expect(changes.single.input.text, 'typed');
    });

    testWidgets('a draft whose box is gone follows the inputs the app gives', (
      tester,
    ) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      final shown = ValueNotifier(true);
      addTearDown(shown.dispose);
      await pumpTable(
        tester,
        ListenableBuilder(
          listenable: Listenable.merge([shown, app]),
          builder: (context, _) => MzTable.builder(
            rowCount: 1,
            rowKey: (i) => i,
            columns: personColumns(),
            controller: controller,
            filtering: shown.value ? app.filtering : null,
          ),
        ),
      );
      await tester.enterText(box(1), 'Os');
      await tester.pump(kMzFilterTypingDelay);
      expect(app['city']?.text, 'Os');
      // The row goes, the app clears its filters, the row comes back: the
      // box shows the app's (empty) input, and reports nothing.
      shown.value = false;
      await tester.pump();
      app.set(const {});
      shown.value = true;
      await tester.pump();
      expect(tester.widget<EditableText>(box(1)).controller.text, '');
      await tester.pump(kMzFilterTypingDelay);
      expect(app.value, isEmpty);
    });
  });
  group('mz_typed_filter_box_code_report_test', () {
    testWidgets('code sets a filter draft, the filter row mounts: is it '
        'reported?', (tester) async {
      final c = MzTableController();
      addTearDown(c.dispose);
      final changes = <MzFilterChange>[];
      // Code fills the box's text before the table shows (a restored view).
      c.filterDraft('a').text = 'from code';
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: SizedBox(
              width: 400,
              height: 300,
              child: MzTable.builder(
                rowCount: 5,
                rowKey: (i) => i,
                controller: c,
                itemExtent: 30,
                columns: [
                  MzColumn(
                    id: 'a',
                    width: const MzColumnWidth.fixed(150),
                    filterKind: MzFilterInputKind.text,
                    text: (i) => 'a$i',
                  ),
                ],
                filtering: MzTableFiltering(onChanged: changes.add),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(changes, isEmpty, reason: 'no user input happened');
    });
  });

  group('regressions & coverage', () {
    testWidgets('Chrome web semantics: empty and non-empty filter boxes expose '
        'a single enabled text field node with tap/focus keyboard actions', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final changes = <MzColumnFilterInput>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: SizedBox(
              width: 200,
              height: 44,
              child: MzTypedFilterBox(
                field: MzColumnFilterField(
                  column: MzColumn(id: 'name', text: (_) => ''),
                  kind: MzFilterInputKind.text,
                  input: null,
                  onChanged: changes.add,
                  values: () => null,
                  label: 'Filter Name',
                ),
                delay: Duration.zero,
              ),
            ),
          ),
        ),
      );
      final node = tester.getSemantics(find.byType(MzTypedFilterBox));
      final data = node.getSemanticsData();
      expect(data.flagsCollection.isTextField, isTrue);
      expect(data.flagsCollection.isEnabled, Tristate.isTrue);
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      expect(data.hasAction(SemanticsAction.focus), isTrue);
      // Hint text is excluded so no child node steals web DOM focus.
      expect(node.childrenCount, 0);

      // Invoking SemanticsAction.tap / focus requests focus & keyboard.
      tester.semantics.tap(find.semantics.byLabel('Filter Name'));
      await tester.pump();
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isTrue,
      );
      // Zero-delay box reports immediately on change.
      await tester.enterText(find.byType(EditableText), 'Ada');
      await tester.pump();
      expect(changes.last.text, 'Ada');
      semantics.dispose();
    });

    testWidgets('swapping controller or column while focused preserves focus '
        'and filterBoxBuilder slot wraps the editable', (tester) async {
      final c1 = MzTableController();
      final c2 = MzTableController();
      addTearDown(c1.dispose);
      addTearDown(c2.dispose);
      var colId = 'a';
      MzTableController? active = c1;
      var submitted = false;
      var mount = true;
      late StateSetter rebuild;
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: MzTableSlots(
              filterBoxBuilder: (context, details) => DecoratedBox(
                key: const ValueKey('slot-wrap'),
                decoration: const BoxDecoration(),
                child: details.child,
              ),
              child: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  if (!mount) return const SizedBox();
                  return SizedBox(
                    width: 200,
                    height: 44,
                    child: MzTypedFilterBox(
                      controller: active,
                      delay: Duration.zero,
                      onSubmitted: () => submitted = true,
                      field: MzColumnFilterField(
                        column: MzColumn(id: colId, text: (_) => ''),
                        kind: MzFilterInputKind.text,
                        input: null,
                        onChanged: (_) => rebuild(() => mount = false),
                        values: () => null,
                        label: 'Filter $colId',
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('slot-wrap')), findsOneWidget);
      await tester.tap(find.byType(EditableText));
      await tester.pump();
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isTrue,
      );
      // Swap controller to null (uses own draft) while focused.
      rebuild(() => active = null);
      await tester.pump();
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isTrue,
      );
      // Swap column id & controller to c2 while focused.
      rebuild(() {
        active = c2;
        colId = 'b';
      });
      await tester.pump();
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isTrue,
      );
      // Typing then submitting unmounts inside onChanged; onSubmitted skipped.
      final filterEditable = tester.widget<EditableText>(
        find.byType(EditableText),
      );
      expect(filterEditable.autofillHints, isNull);
      for (final call in tester.testTextInput.log.where(
        (c) => c.method == 'TextInput.setClient',
      )) {
        final config = (call.arguments as List<Object?>)[1]! as Map;
        expect(config['autofill'], isNull);
      }
      await tester.enterText(find.byType(EditableText), 'x');
      await tester.pump();
      expect(mount, isFalse);
      expect(submitted, isFalse);
    });

    testWidgets(
      'formats DateTime min/max when text is null and clears min/max when '
      'user clears the box',
      (tester) async {
        final reports = <MzColumnFilterInput>[];
        var input = MzColumnFilterInput(
          columnId: 'd',
          min: DateTime(2024, 3, 4),
          max: DateTime(2024, 3, 9),
        );
        late StateSetter rebuild;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return MzTypedFilterBox(
                    delay: Duration.zero,
                    field: MzColumnFilterField(
                      column: const MzColumn(id: 'd', title: 'Date'),
                      kind: MzFilterInputKind.date,
                      input: input,
                      onChanged: (next) {
                        reports.add(next);
                        setState(() => input = next);
                      },
                      values: () => null,
                      label: 'Filter Date',
                    ),
                  );
                },
              ),
            ),
          ),
        );
        final editable = tester.widget<EditableText>(find.byType(EditableText));
        expect(editable.controller.text, '2024-03-04..2024-03-09');

        // Clearing the box emits an empty input (text/min/max all null).
        await tester.enterText(find.byType(EditableText), '');
        await tester.pump();
        expect(reports.single.isEmpty, isTrue);
        expect(reports.single.min, isNull);
        expect(reports.single.max, isNull);
        expect(reports.single.text, isNull);

        // Single-ended DateTime bounds also format cleanly.
        rebuild(
          () => input = MzColumnFilterInput(
            columnId: 'd',
            min: DateTime(2024, 5),
          ),
        );
        await tester.pump();
        expect(
          tester
              .widget<EditableText>(find.byType(EditableText))
              .controller
              .text,
          '>=2024-05-01',
        );
        rebuild(
          () => input = MzColumnFilterInput(
            columnId: 'd',
            max: DateTime(2024, 6, 15),
          ),
        );
        await tester.pump();
        expect(
          tester
              .widget<EditableText>(find.byType(EditableText))
              .controller
              .text,
          '<=2024-06-15',
        );
      },
    );
  });
}
