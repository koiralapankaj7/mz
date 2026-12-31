import 'dart:async' show unawaited;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/filtering/mz_typed_filter_box.dart'
    show MzTypedFilterBox;
import 'package:mz_table/src/material/mz_material_filter_dialog.dart';

import '../support/table_harness.dart';

void main() {
  group('mz material filter dialog table', () {
    late _App app;

    setUp(() => app = _App());
    tearDown(() => app.dispose());

    Widget table({
      required List<_P> rows,
      MzValueChecklist? checklist = const MzValueChecklist(),
    }) => ValueListenableBuilder(
      valueListenable: app,
      builder: (context, inputs, _) => MzTable.builder(
        rowCount: rows.length,
        columns: _columns(rows),
        columnMenu: MzColumnMenu(filterDialog: true, checklist: checklist),
        filtering: MzTableFiltering(
          onChanged: app.report,
          filterRow: false,
          inputs: inputs,
          countsFor: (column) => app.counts(column, rows),
        ),
      ),
    );

    Future<void> pump(
      WidgetTester tester, {
      MzValueChecklist? checklist = const MzValueChecklist(),
      List<_P> rows = _people,
    }) => tester.pumpWidget(
      MaterialApp(
        builder: MzMaterialTableTheme.builder,
        home: Scaffold(
          body: SizedBox(
            width: 500,
            height: 400,
            child: table(rows: rows, checklist: checklist),
          ),
        ),
      ),
    );

    Future<void> openFilter(WidgetTester tester, String title) async {
      final row = renderRow(tester, headerRow());
      final rect = row.debugCellRects[title.toLowerCase()]!;
      await tester.tapAt(
        row.localToGlobal(rect.center),
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Filter…'));
      await tester.pumpAndSettle();
    }

    Finder entry(String label) => find.widgetWithText(CheckboxListTile, label);

    bool? checkedOf(WidgetTester tester, String label) =>
        tester.widget<CheckboxListTile>(entry(label)).value;

    /// The count shown on the entry [label].
    String countOf(WidgetTester tester, String label) => tester
        .widget<Text>(
          find.descendant(
            of: entry(label),
            matching: find.byKey(const ValueKey('mz.valueCount')),
          ),
        )
        .data!;

    Future<void> apply(WidgetTester tester) async {
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
    }

    testWidgets('lists values with counts, blanks and select all', (
      tester,
    ) async {
      await pump(tester);
      await openFilter(tester, 'City');
      expect(find.widgetWithText(TextField, 'Search'), findsOneWidget);
      expect(entry('(Select all)'), findsOneWidget);
      expect(countOf(tester, 'Oslo'), '2');
      expect(countOf(tester, 'Rome'), '1');
      expect(countOf(tester, 'Paris'), '1');
      // null and the empty text are one "(Blanks)" entry.
      expect(countOf(tester, '(Blanks)'), '2');
      for (final label in ['(Select all)', '(Blanks)', 'Oslo', 'Paris']) {
        expect(checkedOf(tester, label), isTrue, reason: label);
      }
    });

    testWidgets('lists the values in the order the app gives them', (
      tester,
    ) async {
      app.fixedCounts = {'Rome': 1, 'Oslo': 2, 'Paris': 1};
      await pump(tester);
      await openFilter(tester, 'City');
      double top(String label) => tester.getTopLeft(entry(label)).dy;
      expect(top('Rome'), lessThan(top('Oslo')));
      expect(top('Oslo'), lessThan(top('Paris')));
    });

    testWidgets('counts follow the other filters, not the column own', (
      tester,
    ) async {
      app.value = const {
        'dept': MzColumnFilterInput(columnId: 'dept', values: {'Dev'}),
        'city': MzColumnFilterInput(columnId: 'city', values: {'Oslo'}),
      };
      await pump(tester);
      await openFilter(tester, 'City');
      // Dev's rows: Oslo, null and ''. Rome and Paris are not among them.
      expect(countOf(tester, 'Oslo'), '1');
      expect(countOf(tester, '(Blanks)'), '2');
      expect(entry('Rome'), findsNothing);
      expect(checkedOf(tester, 'Oslo'), isTrue);
      // Unchecked by the city filter, but still listed with its count.
      expect(checkedOf(tester, '(Blanks)'), isFalse);
      expect(checkedOf(tester, '(Select all)'), isNull);
    });

    testWidgets('the search box narrows the list and the applied values', (
      tester,
    ) async {
      await pump(tester);
      await openFilter(tester, 'City');
      await tester.enterText(find.byType(TextField), 'o');
      await tester.pump();
      expect(entry('Oslo'), findsOneWidget);
      expect(entry('Rome'), findsOneWidget);
      expect(entry('Paris'), findsNothing);
      expect(entry('(Blanks)'), findsNothing);
      await apply(tester);
      // Like Excel: applying a search keeps the checked values it shows.
      expect(
        app['city'],
        const MzColumnFilterInput(columnId: 'city', values: {'Oslo', 'Rome'}),
      );
    });

    testWidgets('Enter in the search box applies, as Apply does', (
      tester,
    ) async {
      await pump(tester);
      await openFilter(tester, 'City');
      await tester.enterText(find.byType(TextField), 'o');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(
        app['city'],
        const MzColumnFilterInput(columnId: 'city', values: {'Oslo', 'Rome'}),
      );
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('select all clears and checks the shown values', (
      tester,
    ) async {
      await pump(tester);
      await openFilter(tester, 'City');
      await tester.tap(entry('(Select all)'));
      await tester.pump();
      expect(checkedOf(tester, 'Oslo'), isFalse);
      expect(checkedOf(tester, '(Select all)'), isFalse);
      await tester.tap(entry('Paris'));
      await tester.pump();
      expect(checkedOf(tester, '(Select all)'), isNull);
      await apply(tester);
      expect(
        app['city'],
        const MzColumnFilterInput(columnId: 'city', values: {'Paris'}),
      );
    });

    testWidgets('unchecking (Blanks) drops null and empty values', (
      tester,
    ) async {
      await pump(tester);
      await openFilter(tester, 'City');
      await tester.tap(entry('(Blanks)'));
      await tester.pump();
      await apply(tester);
      expect(
        app['city'],
        const MzColumnFilterInput(
          columnId: 'city',
          values: {'Oslo', 'Rome', 'Paris'},
        ),
      );
      // Every value checked again removes the filter.
      await openFilter(tester, 'City');
      await tester.tap(entry('(Blanks)'));
      await tester.pump();
      await apply(tester);
      expect(app['city'], isNull);
    });

    testWidgets('a rows source counts, once, when the dialog opens', (
      tester,
    ) async {
      app.fixedCounts = const {'Oslo': 7, 'Lima': 3};
      await pump(tester);
      expect(app.calls, 0);
      await openFilter(tester, 'City');
      expect(app.calls, 1);
      expect(countOf(tester, 'Oslo'), '7');
      expect(countOf(tester, 'Lima'), '3');
      await tester.enterText(find.byType(TextField), 'l');
      await tester.pump();
      expect(app.calls, 1);
    });

    testWidgets('more values than maxValues: the contains field', (
      tester,
    ) async {
      await pump(tester, checklist: const MzValueChecklist(maxValues: 2));
      await openFilter(tester, 'City');
      expect(find.widgetWithText(TextField, 'Contains…'), findsOneWidget);
      expect(entry('Oslo'), findsNothing);
    });

    /// The part of [finder]'s box inside the screen above [keyboard] and
    /// inside every clip around it.
    Rect shownRect(WidgetTester tester, Finder finder, {double keyboard = 0}) {
      final box = tester.renderObject(finder) as RenderBox;
      final size = tester.view.physicalSize / tester.view.devicePixelRatio;
      var rect = box.localToGlobal(Offset.zero) & box.size;
      RenderObject child = box;
      for (var p = box.parent; p != null; child = p, p = p.parent) {
        final clip = p is RenderBox
            ? p.describeApproximatePaintClip(child)
            : null;
        if (clip != null) {
          rect = rect.intersect(
            MatrixUtils.transformRect(p.getTransformTo(null), clip),
          );
        }
      }
      return rect.intersect(
        Rect.fromLTWH(0, 0, size.width, size.height - keyboard),
      );
    }

    bool wholly(WidgetTester tester, Finder finder, {double keyboard = 0}) {
      final shown = shownRect(tester, finder, keyboard: keyboard);
      final size = tester.getSize(finder);
      return !shown.isEmpty &&
          shown.height >= size.height - 0.5 &&
          shown.width >= size.width - 0.5;
    }

    final search = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(EditableText),
    );

    for (final (size, scale, fits) in [
      (const Size(640, 360), 1.0, false),
      (const Size(640, 360), 1.5, false),
      (const Size(844, 390), 2.0, false),
      (const Size(800, 900), 1.0, true),
    ]) {
      testWidgets('the value list fits a ${size.width.toInt()}x'
          '${size.height.toInt()} screen at ${scale}x', (tester) async {
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pump(tester);
        await openFilter(tester, 'Name');
        expect(tester.takeException(), isNull);
        final list = find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(ListView),
        );
        final height = tester.getSize(list).height;
        // "(Select all)" and six names: all of them when they fit; else the
        // search field and the buttons show, and the list takes the room
        // left and scrolls.
        expect(wholly(tester, search), isTrue);
        expect(wholly(tester, find.text('Apply')), isTrue);
        final extent = tester.getSize(entry('Ada')).height;
        if (fits) {
          expect(height, 7 * extent);
        } else {
          expect(height, lessThan(7 * extent));
          expect(height, greaterThanOrEqualTo(extent));
          expect(
            tester.getBottomLeft(list).dy,
            lessThanOrEqualTo(tester.getTopLeft(find.text('Apply')).dy),
          );
          await tester.drag(list, const Offset(0, -400));
          await tester.pumpAndSettle();
          expect(entry('Flo').hitTestable(), findsOneWidget);
        }
      });
    }

    // A phone with the keyboard up: the field typed in and the buttons
    // show; the title gives way first, then the list.
    for (final (size, scale, keyboard) in [
      (const Size(844, 390), 1.0, 200.0),
      (const Size(844, 390), 2.0, 200.0),
      (const Size(667, 375), 1.0, 200.0),
      (const Size(320, 568), 1.0, 290.0),
      (const Size(375, 667), 2.0, 290.0),
      (const Size(360, 740), 1.0, 290.0),
    ]) {
      testWidgets('${size.width.toInt()}x${size.height.toInt()} at ${scale}x '
          'with the keyboard up: the search field and the buttons show', (
        tester,
      ) async {
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        addTearDown(tester.view.resetViewInsets);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pump(tester);
        await openFilter(tester, 'Name');
        tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
        await tester.pumpAndSettle();
        await tester.enterText(search, 'o');
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(wholly(tester, search, keyboard: keyboard), isTrue);
        expect(wholly(tester, find.text('Apply'), keyboard: keyboard), isTrue);
        expect(wholly(tester, find.text('Clear'), keyboard: keyboard), isTrue);
        // Where there is room, the entries show under the field.
        if (size.height - keyboard > 300) {
          expect(wholly(tester, entry('Bo'), keyboard: keyboard), isTrue);
        }
      });
    }

    testWidgets('with room, the dialog keeps its title', (tester) async {
      await pump(tester);
      await openFilter(tester, 'Name');
      final title = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.textContaining('Name'),
      );
      expect(title, findsOneWidget);
      expect(wholly(tester, title), isTrue);
    });

    for (final scale in [1.0, 1.5, 2.0, 3.0]) {
      testWidgets('at ${scale}x an entry holds its label', (tester) async {
        tester.view
          ..physicalSize = const Size(900, 1400)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pump(tester);
        await openFilter(tester, 'Dept');
        final tile = tester.getRect(entry('Ops'));
        final label = tester.getRect(
          find.descendant(of: entry('Ops'), matching: find.text('Ops')),
        );
        expect(label.top, greaterThanOrEqualTo(tile.top), reason: '$label');
        expect(label.bottom, lessThanOrEqualTo(tile.bottom), reason: '$tile');
        // As close to the centre as at the normal size.
        expect((label.center.dy - tile.center.dy).abs(), lessThanOrEqualTo(4));
        // Normal text keeps the 40 px entries.
        if (scale == 1) expect(tile.height, 40);
      });
    }

    // A list that scrolls builds entries outside its clip (its cache
    // extent): Tab and Shift+Tab never stop on one the user cannot see, and
    // the list is one run between the search field and the buttons.
    for (final back in [false, true]) {
      testWidgets('${back ? 'Shift+Tab' : 'Tab'} round a long list stops only '
          'where it shows', (tester) async {
        final many = <_P>[
          for (var i = 0; i < 40; i++) (name: 'P$i', city: null, dept: 'Ops'),
        ];
        await pump(tester, rows: many);
        await openFilter(tester, 'Name');
        String? at() {
          final context = FocusManager.instance.primaryFocus?.context;
          if (context?.findAncestorWidgetOfExactType<EditableText>() != null) {
            return 'field';
          }
          final tile = context
              ?.findAncestorWidgetOfExactType<CheckboxListTile>();
          if (tile != null) {
            final label = (tile.title! as Row).children.first as Expanded;
            return (label.child as Text).data;
          }
          final button = context?.findAncestorWidgetOfExactType<TextButton>();
          return (button?.child as Text?)?.data;
        }

        expect(at(), 'field');
        final hidden = <String?>[];
        final stops = <String?>[];
        for (var i = 0; i < 200; i++) {
          if (back) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          if (back) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          await tester.pumpAndSettle();
          if (at() == 'field') break;
          stops.add(at());
          final box =
              FocusManager.instance.primaryFocus!.context!.findRenderObject()!
                  as RenderBox;
          final shown = shownRect(
            tester,
            find
                .byElementPredicate(
                  (e) => e.renderObject == box,
                  skipOffstage: false,
                )
                .first,
          );
          if (shown.height < box.size.height / 2) hidden.add(at());
        }
        expect(at(), 'field', reason: 'Tab comes back to the field');
        expect(hidden, isEmpty);
        expect(stops.toSet(), hasLength(stops.length), reason: '$stops');
        if (back) {
          // Apply first (the quick way back to it), then up the list from
          // the entry nearest the buttons.
          expect(stops.take(2), ['Apply', 'Clear']);
          expect(stops.last, '(Select all)');
        } else {
          // "(Select all)", the 40 names in turn, Clear and Apply.
          expect(stops, hasLength(43));
          expect(stops.first, '(Select all)');
          expect(stops.skip(41), ['Clear', 'Apply']);
        }
      });
    }

    testWidgets("without a checklist nothing is counted: the column's box", (
      tester,
    ) async {
      await pump(tester, checklist: null);
      await openFilter(tester, 'City');
      expect(app.calls, 0);
      expect(find.byType(MzTypedFilterBox), findsOneWidget);
      expect(entry('(Select all)'), findsNothing);
      expect(find.byKey(const ValueKey('mz.valueCount')), findsNothing);
      // The box reports as it is typed in; the table shows the app's input.
      await tester.enterText(find.byType(EditableText), 'Os');
      await tester.pump();
      expect(
        app['city'],
        const MzColumnFilterInput(columnId: 'city', text: 'Os'),
      );
    });
  });

  group('mz material filter dialog', () {
    group('the value checklist', () {
      testWidgets('blanks come first, then the values with their counts', (
        tester,
      ) async {
        await _openChecklist(tester);
        expect(find.text('Filter City'), findsOneWidget);
        expect(_labels(tester), [
          '(Select all)',
          '(Blanks)',
          'Oslo',
          'Rome',
          'Lima',
        ]);
        String countOf(String label) => tester
            .widget<Text>(
              find.descendant(
                of: _tile(label),
                matching: find.byKey(const ValueKey('mz.valueCount')),
              ),
            )
            .data!;
        expect(countOf('(Blanks)'), '3');
        expect(countOf('Oslo'), '4');
        expect(countOf('Lima'), '0');
      });

      testWidgets('everything ticked applies as no filter', (tester) async {
        final reports = await _openChecklist(tester);
        await tester.tap(find.text('Apply'));
        await tester.pumpAndSettle();
        expect(reports.single.columnId, 'city');
        expect(reports.single.values, isNull);
        expect(_dialog(), findsNothing);
      });

      testWidgets('an unticked value is left out; blanks go together', (
        tester,
      ) async {
        final reports = await _openChecklist(tester);
        await tester.tap(_tile('Rome'));
        await tester.tap(_tile('(Blanks)'));
        await tester.pump();
        expect(
          tester.widget<CheckboxListTile>(_tile('(Select all)')).value,
          isNull,
        );
        await tester.tap(find.text('Apply'));
        await tester.pumpAndSettle();
        expect(reports.single.values, {'Oslo', 'Lima'});
      });

      testWidgets('a search narrows the list and select all ticks the shown', (
        tester,
      ) async {
        final reports = await _openChecklist(tester, checked: const {});
        await tester.enterText(find.byType(TextField), 'O');
        await tester.pump();
        // "Oslo" and "Rome" hold an o, in any case.
        expect(_labels(tester), ['(Select all)', 'Oslo', 'Rome']);
        await tester.tap(_tile('(Select all)'));
        await tester.pump();
        expect(tester.widget<CheckboxListTile>(_tile('Oslo')).value, isTrue);
        // Enter applies the ticked shown values.
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(reports.single.values, {'Oslo', 'Rome'});
        expect(_dialog(), findsNothing);
      });

      testWidgets('the search opens with the query it is given', (
        tester,
      ) async {
        await _openChecklist(tester, query: 'lim');
        expect(_labels(tester), ['(Select all)', 'Lima']);
      });

      testWidgets('clear reports no filter', (tester) async {
        final reports = await _openChecklist(tester, checked: const {'Oslo'});
        await tester.tap(find.text('Clear'));
        await tester.pumpAndSettle();
        expect(reports.single.values, isNull);
        expect(reports.single.isEmpty, isTrue);
        expect(_dialog(), findsNothing);
      });

      testWidgets('on a short screen the title gives way to the list', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(800, 300);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await _openChecklist(tester);
        expect(find.byType(TextField).hitTestable(), findsOneWidget);
        expect(find.text('Apply').hitTestable(), findsOneWidget);
        expect(find.text('Filter City').hitTestable(), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets(
        'search with 0 matches shows empty feedback, hides Select all, and '
        'disables Apply and Enter submit',
        (tester) async {
          final reports = await _openChecklist(tester);
          await tester.enterText(find.byType(TextField), 'zzzzz');
          await tester.pump();
          expect(find.text('No matching values'), findsOneWidget);
          expect(_tile('(Select all)'), findsNothing);
          final applyBtn = tester.widget<TextButton>(
            find.widgetWithText(TextButton, 'Apply'),
          );
          expect(applyBtn.onPressed, isNull);
          // Pressing Enter in the search box does not apply values: {}.
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pumpAndSettle();
          expect(_dialog(), findsOneWidget);
          expect(reports, isEmpty);
          // Clear remains enabled.
          await tester.tap(find.text('Clear'));
          await tester.pumpAndSettle();
          expect(_dialog(), findsNothing);
          expect(reports.single.values, isNull);
        },
      );
    });

    group('the contains dialog reports an input', () {
      testWidgets('typed text, as text', (tester) async {
        final inputs = await _openContains(tester);
        await tester.enterText(find.byType(TextField), ' Os ');
        await tester.tap(find.text('Apply'));
        await tester.pumpAndSettle();
        expect(inputs, [
          const MzColumnFilterInput(columnId: 'city', text: 'Os'),
        ]);
        expect(_dialog(), findsNothing);
      });

      testWidgets('an unticked value, as the kept values', (tester) async {
        final inputs = await _openContains(tester);
        await tester.tap(find.text('Rome'));
        await tester.pump();
        await tester.tap(find.text('Apply'));
        await tester.pumpAndSettle();
        expect(inputs, [
          const MzColumnFilterInput(columnId: 'city', values: {'Oslo'}),
        ]);
      });

      testWidgets('clear, as an empty input', (tester) async {
        final inputs = await _openContains(tester);
        await tester.tap(find.text('Clear'));
        await tester.pumpAndSettle();
        expect(inputs.single.isEmpty, isTrue);
        expect(inputs.single.columnId, 'city');
      });

      testWidgets('a local Localizations.override reaches it', (tester) async {
        await _openContains(tester, values: null, wrap: _shouted);
        expect(find.text('APPLY'), findsOneWidget);
        expect(find.text('CLEAR'), findsOneWidget);
      });

      testWidgets('a search without a match says so in the words of the app', (
        tester,
      ) async {
        await _openChecklist(tester, wrap: _shouted);
        await tester.enterText(find.byType(TextField), 'zzzzz');
        await tester.pump();
        expect(find.text('NOTHING'), findsOneWidget);
      });

      testWidgets(
        're-entrant onChanged popping dialog never double-pops Navigator, '
        'and value filter dialog clips cleanly on tiny height & supports '
        'keyboard Enter submit (#56, #57)',
        (tester) async {
          late BuildContext rootCtx;
          var calls = 0;
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: Builder(
                  builder: (context) {
                    rootCtx = context;
                    return const Text('HomeScreen');
                  },
                ),
              ),
            ),
          );
          const col = MzColumn(
            id: 'city',
            title: 'City',
            width: MzColumnWidth.fixed(120),
          );
          // 1. Text filter dialog where onChanged pops the route itself (#56).
          final textDetails = MzColumnFilterDetails(
            column: col,
            title: 'Filter City',
            query: '',
            values: null,
            checked: const {},
            format: (v) => '$v',
            onChanged: (_) {
              calls++;
              Navigator.of(rootCtx).pop();
            },
          );
          final future1 = mzShowMaterialFilterDialog(rootCtx, textDetails);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Apply'));
          await tester.pumpAndSettle();
          await future1;
          expect(calls, 1);
          expect(find.text('HomeScreen'), findsOneWidget);

          // 2. Value filter dialog with keyboard submit (#56, #57).
          final vals = [for (var i = 0; i < 30; i++) 'City $i'];
          final valueDetails = MzColumnFilterDetails(
            column: col,
            title: 'Filter City',
            query: '',
            checklist: const MzValueChecklist(),
            values: vals,
            counts: {for (final v in vals) v: 1},
            checked: vals.toSet(),
            format: (v) => '$v',
            onChanged: (_) {
              calls++;
              Navigator.of(rootCtx).pop();
            },
          );
          final future2 = mzShowMaterialFilterDialog(rootCtx, valueDetails);
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(TextField), 'City 1');
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pumpAndSettle();
          await future2;
          expect(calls, 2);
          expect(find.text('HomeScreen'), findsOneWidget);

          // 3. Value filter dialog on tiny 120px viewport clips cleanly (#57).
          tester.view.physicalSize = const Size(400, 120);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final tinyVals = [for (var i = 0; i < 20; i++) 'V$i'];
          final tinyDetails = MzColumnFilterDetails(
            column: col,
            title: 'Filter City',
            query: '',
            checklist: const MzValueChecklist(),
            values: tinyVals,
            counts: {for (final v in tinyVals) v: 1},
            checked: tinyVals.toSet(),
            format: (v) => '$v',
            onChanged: (_) {},
          );
          final future3 = mzShowMaterialFilterDialog(rootCtx, tinyDetails);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.tap(find.text('Clear'));
          await tester.pumpAndSettle();
          await future3;
        },
      );

      testWidgets(
        'mzShowMaterialFilterBox clears invalid state on edit and guards '
        're-entrant pop (#56, #60)',
        (tester) async {
          late BuildContext rootCtx;
          await tester.pumpWidget(
            MaterialApp(
              home: MzMaterialTableTheme(
                child: Scaffold(
                  body: Builder(
                    builder: (context) {
                      rootCtx = context;
                      return const Text('BoxHome');
                    },
                  ),
                ),
              ),
            ),
          );
          const col = MzColumn(
            id: 'date',
            title: 'Date',
            filterKind: MzFilterInputKind.date,
            width: MzColumnWidth.fixed(140),
          );
          final details = MzColumnFilterField(
            column: col,
            kind: MzFilterInputKind.date,
            input: const MzColumnFilterInput(columnId: 'date', text: 'bad'),
            invalid: true,
            onChanged: (_) {},
            values: () => null,
            label: 'Filter Date',
          );
          final future = mzShowMaterialFilterBox(rootCtx, details);
          await tester.pumpAndSettle();
          expect(find.byIcon(Icons.error_outline), findsOneWidget);
          // Typing clears the invalid error state (#60).
          await tester.enterText(find.byType(EditableText), '2025-01-01');
          await tester.pump();
          expect(find.byIcon(Icons.error_outline), findsNothing);
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pumpAndSettle();
          await future;
          expect(find.text('BoxHome'), findsOneWidget);

          // MzFilterSetInput second tap toggles menu closed.
          final setField = MzColumnFilterField(
            column: const MzColumn(
              id: 's',
              title: 'S',
              width: MzColumnWidth.fixed(120),
            ),
            kind: MzFilterInputKind.set,
            input: null,
            onChanged: (_) {},
            values: () => const ['x', 'y'],
            label: 'Filter S',
          );
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: 140,
                  height: 40,
                  child: mzMaterialFilterInput(setField),
                ),
              ),
            ),
          );
          await tester.tap(find.text('All'));
          await tester.pumpAndSettle();
          expect(find.text('x'), findsOneWidget);
          await tester.tap(find.text('All').first);
          await tester.pumpAndSettle();
        },
      );

      testWidgets(
        'mzShowMaterialFilterDialog intrinsics, dry layout, M2 titleLarge, and '
        'TextField onSubmitted',
        (tester) async {
          MzColumnFilterInput? reported;
          final col = MzColumn(id: 'c', title: 'City', text: (_) => '');
          var dense = false;
          late StateSetter rebuild;
          late BuildContext hostContext;
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(useMaterial3: false),
              home: Scaffold(
                body: StatefulBuilder(
                  builder: (context, setState) {
                    rebuild = setState;
                    return Theme(
                      data: Theme.of(context).copyWith(
                        visualDensity: dense
                            ? VisualDensity.compact
                            : VisualDensity.standard,
                      ),
                      child: Builder(
                        builder: (ctx) {
                          hostContext = ctx;
                          return const SizedBox();
                        },
                      ),
                    );
                  },
                ),
              ),
            ),
          );
          // 1. Open checklist dialog -> M2 titleLarge + layout dryLayout.
          unawaited(
            mzShowMaterialFilterDialog(
              hostContext,
              MzColumnFilterDetails(
                column: col,
                title: 'City',
                query: '',
                values: const ['A', 'B', 'C'],
                checked: const {},
                format: (v) => '$v',
                checklist: const MzValueChecklist(),
                onChanged: (v) => reported = v,
              ),
            ),
          );
          await tester.pumpAndSettle();
          RenderBox? sheetBox;
          void walk(RenderObject o) {
            if (o.runtimeType.toString() == '_RenderMzValueFilterLayout') {
              sheetBox = o as RenderBox;
              return;
            }
            o.visitChildren(walk);
          }

          walk(tester.renderObject(find.byType(AlertDialog)));
          expect(sheetBox, isNotNull);
          expect(
            sheetBox!.getDryLayout(
              const BoxConstraints(maxWidth: 320, maxHeight: 360),
            ),
            isNot(Size.zero),
          );
          rebuild(() => dense = true);
          await tester.pumpAndSettle();
          Navigator.of(hostContext).pop();
          await tester.pumpAndSettle();

          // 2. Open plain contains dialog and hit onSubmitted.
          unawaited(
            mzShowMaterialFilterDialog(
              hostContext,
              MzColumnFilterDetails(
                column: col,
                title: 'City',
                query: '',
                values: null,
                checked: const {},
                format: (v) => '$v',
                onChanged: (v) => reported = v,
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(TextField), 'Ada');
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pumpAndSettle();
          expect(reported?.text, 'Ada');
        },
      );
    });
  });
}

typedef _P = ({String name, String? city, String dept});

const List<_P> _people = [
  (name: 'Ada', city: 'Oslo', dept: 'Ops'),
  (name: 'Bo', city: 'Rome', dept: 'Ops'),
  (name: 'Cy', city: 'Oslo', dept: 'Dev'),
  (name: 'Di', city: null, dept: 'Dev'),
  (name: 'Ed', city: '', dept: 'Dev'),
  (name: 'Flo', city: 'Paris', dept: 'Ops'),
];

Object? _read(Object id, _P p) => switch (id) {
  'name' => p.name,
  'city' => p.city,
  _ => p.dept,
};

List<MzColumn> _columns(List<_P> rows) => [
  MzColumn(
    id: 'name',
    title: 'Name',
    width: const MzColumnWidth.fixed(100),
    text: (i) => rows[i].name,
  ),
  for (final (id, title) in [('city', 'City'), ('dept', 'Dept')])
    MzColumn(
      id: id,
      title: title,
      width: const MzColumnWidth.fixed(100),
      value: (i) => _read(id, rows[i]),
    ),
];

/// The app's side: the inputs it keeps, and the counts it gives.
class _App extends ValueNotifier<Map<Object, MzColumnFilterInput>> {
  _App() : super(const {});

  /// The counts the app gives in place of its own (a rows source that
  /// counts values itself), or null.
  Map<Object?, int>? fixedCounts;

  int calls = 0;

  void report(MzFilterChange change) => value = change.applyTo(value);

  MzColumnFilterInput? operator [](Object id) {
    final input = value[id];
    return input == null || input.isEmpty ? null : input;
  }

  /// The values of [column] over [rows] with every other column's kept
  /// values applied, each with its number of rows.
  Map<Object?, int> counts(MzColumn column, List<_P> rows) {
    calls++;
    if (fixedCounts case final counts?) return counts;
    final counts = <Object?, int>{};
    for (final row in rows) {
      var kept = true;
      for (final MapEntry(:key, value: input) in value.entries) {
        final values = input.values;
        if (key == column.id || values == null) continue;
        if (!values.contains(_read(key, row))) kept = false;
      }
      if (!kept) continue;
      final v = _read(column.id, row);
      counts[v] = (counts[v] ?? 0) + 1;
    }
    return counts;
  }
}

// --- Helpers from mz_material_filter_dialog_test.dart ---
final _column = MzColumn(id: 'city', title: 'City', text: (i) => 'c$i');

Future<void> _pump(
  WidgetTester tester,
  MzColumnFilterDetails details, {
  Widget Function(Widget child)? wrap,
}) async {
  final child = Builder(
    builder: (context) => TextButton(
      onPressed: () => MzMaterialTableSlots.showFilterDialog(context, details),
      child: const Text('open'),
    ),
  );
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: wrap == null ? child : Builder(builder: (_) => wrap(child)),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Finder _dialog() => find.byType(AlertDialog);

// --- The value checklist ---------------------------------------------------

Future<List<MzColumnFilterInput>> _openChecklist(
  WidgetTester tester, {
  Set<Object?>? checked,
  String query = '',
  Widget Function(Widget child)? wrap,
}) async {
  final reports = <MzColumnFilterInput>[];
  await _pump(
    tester,
    MzColumnFilterDetails(
      column: _column,
      title: 'Filter City',
      query: query,
      values: const [null, 'Oslo', '', 'Rome', 'Lima'],
      counts: const {null: 1, 'Oslo': 4, '': 2, 'Rome': 3},
      checked: checked ?? const {null, 'Oslo', '', 'Rome', 'Lima'},
      checklist: const MzValueChecklist(),
      format: (value) => '$value',
      onChanged: reports.add,
    ),
    wrap: wrap,
  );
  return reports;
}

List<String> _labels(WidgetTester tester) => [
  for (final tile in tester.widgetList<CheckboxListTile>(
    find.byType(CheckboxListTile),
  ))
    tester
        .widget<Text>(
          find
              .descendant(of: find.byWidget(tile), matching: find.byType(Text))
              .first,
        )
        .data!,
];

Finder _tile(String label) => find.widgetWithText(CheckboxListTile, label);

// --- The "contains" dialog -------------------------------------------------

Future<List<MzColumnFilterInput>> _openContains(
  WidgetTester tester, {
  List<Object?>? values = const ['Oslo', 'Rome'],
  Widget Function(Widget child)? wrap,
}) async {
  final reports = <MzColumnFilterInput>[];
  await _pump(
    tester,
    MzColumnFilterDetails(
      column: _column,
      title: 'Filter',
      query: '',
      values: values,
      checked: values?.toSet() ?? const {},
      format: (v) => '$v',
      onChanged: reports.add,
    ),
    wrap: wrap,
  );
  return reports;
}

/// [child] under other strings, marked as a table marks its own for the routes
/// it opens.
Widget _shouted(Widget child) => Builder(
  builder: (context) => Localizations.override(
    context: context,
    delegates: const [_ShoutingDelegate()],
    child: Builder(
      builder: (context) => MzTableLocalizations.scope(context, child: child),
    ),
  ),
);

class _Shouting extends DefaultMzTableLocalizations {
  const _Shouting();

  @override
  String get apply => 'APPLY';

  @override
  String get clear => 'CLEAR';

  @override
  String get filterNoMatches => 'NOTHING';
}

class _ShoutingDelegate extends LocalizationsDelegate<MzTableLocalizations> {
  const _ShoutingDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MzTableLocalizations> load(Locale locale) =>
      SynchronousFuture(const _Shouting());

  @override
  bool shouldReload(_ShoutingDelegate old) => false;
}
