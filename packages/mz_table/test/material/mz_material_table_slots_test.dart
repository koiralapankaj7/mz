import 'dart:async';

import 'package:flutter/gestures.dart' show PointerDeviceKind, kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderCustomPaint;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/material/mz_material_table_slots.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart'
    show MzTableRowRole;

import '../support/edit_harness.dart';
import '../support/table_harness.dart';

void main() {
  group('mz material table slots', () {
    testWidgets('the column menu is a Material panel; the keys walk it', (
      tester,
    ) async {
      final sorts = <MzSortChange>[];
      await _pumpMaterial(
        tester,
        MzTable.builder(
          rowCount: 10,
          columns: _columns,
          itemExtent: 30,
          sorting: MzTableSorting(sortKeys: const [], onSort: sorts.add),
          pinning: MzTablePinning(onPinChanged: (_) {}),
          columnMenu: const MzColumnMenu(),
        ),
      );
      await _rightClickHeader(tester, 'b');
      expect(find.text('Sort ascending'), findsOneWidget);
      expect(
        find.ancestor(
          of: find.text('Sort ascending'),
          matching: find.byType(InkWell),
        ),
        findsOneWidget,
      );
      expect(find.byType(PopupMenuDivider), findsOneWidget);
      // The first entry has the focus; Down and Enter choose the second.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(sorts.single.order, MzSortOrder.descending);
      expect(find.text('Sort ascending'), findsNothing);
    });

    // Ported from test/legacy/columns/mz_column_menu_header_test.dart.
    testWidgets('in a right-to-left table the English entries keep their '
        'ellipsis at their end', (tester) async {
      tester.view
        ..physicalSize = const Size(800, 600)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MzMaterialTableTheme.builder(
            context,
            Directionality(textDirection: TextDirection.rtl, child: child!),
          ),
          home: Scaffold(
            body: MzTable.builder(
              rowCount: 10,
              columns: _columns,
              itemExtent: 30,
              columnMenu: const MzColumnMenu(
                filterDialog: true,
                columnChooser: true,
              ),
              filtering: MzTableFiltering(onChanged: (_) {}, filterRow: false),
              // The chooser shows only where the app takes its changes.
              columnHiding: MzColumnHiding(onChanged: (_) {}),
            ),
          ),
        ),
      );
      await _rightClickHeader(tester, 'b');
      TextDirection? directionOf(String label) => tester
          .widget<RichText>(
            find.descendant(
              of: find.text(label),
              matching: find.byType(RichText),
            ),
          )
          .textDirection;
      expect(directionOf('Filter…'), TextDirection.ltr);
      expect(directionOf('Columns…'), TextDirection.ltr);
      // Entries in the table's own direction sit at its start as before.
      final entry = tester.getRect(find.text('Filter…'));
      final menu = tester.getRect(
        find
            .ancestor(of: find.text('Filter…'), matching: find.byType(Material))
            .first,
      );
      expect(menu.right - entry.right, lessThan(menu.width / 2));
    });

    testWidgets('the tooltip bubble takes the TooltipTheme', (tester) async {
      tester.view
        ..physicalSize = const Size(800, 600)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const fill = Color(0xff123456);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            tooltipTheme: const TooltipThemeData(
              decoration: BoxDecoration(color: fill),
            ),
          ),
          builder: MzMaterialTableTheme.builder,
          home: Scaffold(
            body: MzTable.builder(
              rowCount: 3,
              columns: [
                MzColumn(
                  id: 'a',
                  width: const MzColumnWidth.fixed(150),
                  text: (r) => 'a$r',
                  tooltip: (r) => 'tip $r',
                ),
              ],
              itemExtent: 30,
              tooltips: const MzCellTooltips(),
            ),
          ),
        ),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: const Offset(700, 500));
      final row = rowsOf(
        tester,
        role: MzTableRowRole.data,
      ).firstWhere((r) => r.index == 1);
      await mouse.moveTo(row.localToGlobal(const Offset(40, 15)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('tip 1'), findsOneWidget);
      final box = tester.widget<Container>(
        find.ancestor(of: find.text('tip 1'), matching: find.byType(Container)),
      );
      expect((box.decoration! as BoxDecoration).color, fill);
    });

    group("the date editor opens Material's date picker", () {
      late List<MzCellEditEvent> events;
      late MzTableController controller;

      Future<void> pump(WidgetTester tester) async {
        events = [];
        controller = MzTableController();
        addTearDown(controller.dispose);
        await _pumpMaterial(
          tester,
          MzTableTheme(
            data: const MzTableThemeData(dataRowHeight: editRowHeight),
            child: MzTable.builder(
              rowCount: 3,
              rowKey: (r) => r,
              itemExtent: editRowHeight,
              controller: controller,
              navigation: const MzTableNavigation.cells(),
              editing: MzTableEditing(onEdit: events.add),
              columns: [
                MzColumn(
                  id: 'when',
                  type: MzColumnType.date(
                    value: (r) => DateTime(2026, 3, 7 + r),
                    editable: true,
                  ),
                ),
              ],
            ),
          ),
        );
        await tapCell(tester, 1, 'when');
        await tester.sendKeyEvent(LogicalKeyboardKey.f2);
        await tester.pumpAndSettle();
      }

      List<MzCellEditEnd> ends() => [...events.whereType<MzCellEditEnd>()];

      testWidgets('a pick commits the date', (tester) async {
        await pump(tester);
        expect(find.byType(DatePickerDialog), findsOneWidget);
        await tester.tap(find.text('20'));
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(find.byType(DatePickerDialog), findsNothing);
        expect(ends().single.value, DateTime(2026, 3, 20));
        expect(ends().single.cancelled, isFalse);
      }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

      testWidgets('Cancel cancels the edit', (tester) async {
        await pump(tester);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.byType(DatePickerDialog), findsNothing);
        expect(ends().single.cancelled, isTrue);
        expect(controller.cursor.value?.active, isFalse);
      }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

      testWidgets('it opens on the nearest navigator', (tester) async {
        tester.view
          ..physicalSize = const Size(800, 600)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final inner = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          MaterialApp(
            builder: MzMaterialTableTheme.builder,
            home: Scaffold(
              body: Navigator(
                key: inner,
                onGenerateRoute: (_) => MaterialPageRoute<void>(
                  builder: (_) => MzTable.builder(
                    rowCount: 3,
                    rowKey: (r) => r,
                    itemExtent: editRowHeight,
                    navigation: const MzTableNavigation.cells(),
                    editing: MzTableEditing(onEdit: (_) {}),
                    columns: [
                      MzColumn(
                        id: 'when',
                        type: MzColumnType.date(
                          value: (r) => DateTime(2026, 3, 7),
                          editable: true,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tapCell(tester, 1, 'when');
        await tester.sendKeyEvent(LogicalKeyboardKey.f2);
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(inner),
            matching: find.byType(DatePickerDialog),
          ),
          findsOneWidget,
        );
      }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
    });

    // A nested, right-to-left, 2x page inside a left-to-right app: the
    // table's dialogs take its Directionality and MediaQuery, and the side
    // sheet opens on its navigator.
    group("the dialogs take the nearest page's direction and text scale", () {
      final inner = GlobalKey<NavigatorState>();

      Future<BuildContext> pumpNested(WidgetTester tester) async {
        tester.view
          ..physicalSize = const Size(800, 600)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        late BuildContext page;
        await tester.pumpWidget(
          MaterialApp(
            builder: MzMaterialTableTheme.builder,
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2)),
                  child: Navigator(
                    key: inner,
                    onGenerateRoute: (_) => MaterialPageRoute<void>(
                      builder: (context) {
                        page = context;
                        return Material(
                          child: MzTable.builder(
                            rowCount: 3,
                            columns: _columns,
                            columnMenu: const MzColumnMenu(
                              filterDialog: true,
                              columnChooser: true,
                            ),
                            filtering: MzTableFiltering(
                              onChanged: (_) {},
                              filterRow: false,
                            ),
                            columnHiding: MzColumnHiding(onChanged: (_) {}),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        return page;
      }

      void expectNested(WidgetTester tester, Finder finder) {
        expect(finder, findsOneWidget);
        final element = tester.element(finder);
        expect(Directionality.of(element), TextDirection.rtl);
        expect(MediaQuery.textScalerOf(element).scale(10), 20);
      }

      for (final entry in ['Filter…', 'Columns…']) {
        testWidgets('the $entry dialog', (tester) async {
          await pumpNested(tester);
          await _rightClickHeader(tester, 'b');
          await tester.tap(find.text(entry));
          await tester.pumpAndSettle();
          expectNested(tester, find.byType(AlertDialog));
        });
      }

      testWidgets('the side sheet opens on the nearest navigator', (
        tester,
      ) async {
        final page = await pumpNested(tester);
        MzMaterialTableSlots.showSideSheet(
          page,
          MzSideSheetDetails(
            title: 'Sheet',
            builder: (context, close) => const Text('sheet body'),
          ),
        ).ignore();
        await tester.pumpAndSettle();
        expectNested(tester, find.text('sheet body'));
        expect(
          find.descendant(
            of: find.byKey(inner),
            matching: find.text('sheet body'),
          ),
          findsOneWidget,
        );
      });
    });
  });

  group('editors', () {
    testWidgets('without a style the decoration is dense and bare', (
      tester,
    ) async {
      final context = await _context(tester);
      final decoration = mzMaterialEditorDecoration(
        context,
        MzCellEditorKind.text,
        null,
      );
      expect(decoration.isDense, isTrue);
      expect(decoration.border, InputBorder.none);
      expect(
        decoration.contentPadding,
        const EdgeInsets.symmetric(horizontal: 8),
      );
      expect(decoration.filled, isNull);
    });

    testWidgets('a style sets the padding, fill and borders', (tester) async {
      final context = await _context(tester);
      const style = MzCellEditorStyle(
        contentPadding: EdgeInsets.all(3),
        fillColor: Color(0xffeeeeee),
        border: RoundedRectangleBorder(
          side: _side,
          borderRadius: BorderRadius.all(Radius.circular(6)),
        ),
        enabledBorder: StadiumBorder(side: _side),
        focusedBorder: _focused,
        errorBorder: _error,
      );
      final decoration = mzMaterialEditorDecoration(
        context,
        MzCellEditorKind.number,
        style,
      );
      expect(decoration.contentPadding, const EdgeInsets.all(3));
      expect(decoration.filled, isTrue);
      expect(decoration.fillColor, const Color(0xffeeeeee));
      // A rounded box keeps its corners; another outline keeps its side.
      expect(
        decoration.border,
        const OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(6)),
          borderSide: _side,
        ),
      );
      expect(
        decoration.enabledBorder,
        const OutlineInputBorder(borderSide: _side),
      );
      expect(decoration.focusedBorder, _focused);
      // With an error, the error border is every border.
      final error = mzMaterialEditorDecoration(
        context,
        MzCellEditorKind.number,
        style,
        error: true,
      );
      expect(error.border, _error);
      expect(error.enabledBorder, _error);
      expect(error.focusedBorder, _error);
    });

    testWidgets('the decoration builder gets the kind and the decoration', (
      tester,
    ) async {
      final context = await _context(tester);
      final seen = <MzCellEditorKind>[];
      final decoration = mzMaterialEditorDecoration(
        context,
        MzCellEditorKind.date,
        null,
        builder: (context, kind, decoration) {
          seen.add(kind);
          return decoration.copyWith(hintText: 'when');
        },
      );
      expect(seen, [MzCellEditorKind.date]);
      expect(decoration.hintText, 'when');
      expect(decoration.isDense, isTrue);
    });

    testWidgets('the editor box decorates with a style', (tester) async {
      Future<void> show(MzCellEditorBoxDetails details) => tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: Builder(
              builder: (context) => mzMaterialEditorBox(context, details),
            ),
          ),
        ),
      );
      await show(
        const MzCellEditorBoxDetails(
          kind: MzCellEditorKind.choice,
          child: Text('Oslo'),
        ),
      );
      expect(find.byType(InputDecorator), findsNothing);
      expect(find.text('Oslo'), findsOneWidget);
      await show(
        const MzCellEditorBoxDetails(
          kind: MzCellEditorKind.text,
          child: Text('Oslo'),
        ),
      );
      expect(find.byType(InputDecorator), findsOneWidget, reason: 'a field');
      await show(
        const MzCellEditorBoxDetails(
          kind: MzCellEditorKind.choice,
          style: MzCellEditorStyle(fillColor: Color(0xffeeeeee)),
          focused: true,
          child: Text('Oslo'),
        ),
      );
      final decorator = tester.widget<InputDecorator>(
        find.byType(InputDecorator),
      );
      expect(decorator.isFocused, isTrue);
      expect(decorator.isEmpty, isFalse);
      expect(decorator.decoration.fillColor, const Color(0xffeeeeee));
    });

    testWidgets(
      'outlined Material editor box centers tall CJK text without crushing '
      'line height in a compact row',
      (tester) async {
        final textController = TextEditingController(text: '你好世界');
        final focusNode = FocusNode();
        addTearDown(textController.dispose);
        addTearDown(focusNode.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Material(
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 280,
                  height: 28,
                  child: Builder(
                    builder: (context) => mzMaterialEditorBox(
                      context,
                      MzCellEditorBoxDetails(
                        kind: MzCellEditorKind.text,
                        style: MzCellEditorStyle.outlined(),
                        focused: true,
                        child: EditableText(
                          controller: textController,
                          focusNode: focusNode,
                          style: const TextStyle(
                            fontSize: 16,
                            height: 1.4,
                            color: Color(0xff000000),
                          ),
                          cursorColor: const Color(0xff000000),
                          backgroundCursorColor: const Color(0xffffffff),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final decoratorRect = tester.getRect(find.byType(InputDecorator));
        final editableRect = tester.getRect(find.byType(EditableText));
        expect(decoratorRect.height, closeTo(28, 0.5));
        expect(editableRect.height, greaterThanOrEqualTo(22));
        expect(editableRect.top, greaterThanOrEqualTo(decoratorRect.top));
        expect(editableRect.bottom, lessThanOrEqualTo(decoratorRect.bottom));
        expect(editableRect.center.dy, closeTo(decoratorRect.center.dy, 1.5));
      },
    );

    group('in a table under MzMaterialTableTheme', () {
      final items = [(name: 'a', done: true, due: DateTime(2024, 3, 7))];
      Widget table({MzCellEditorStyle? style}) => MzMaterialTableTheme(
        child: MzTableTheme.merge(
          data: MzTableThemeData(
            dataRowHeight: 40,
            editorTheme: style == null
                ? null
                : MzCellEditorThemeData(text: style, date: style),
          ),
          child: MzTable.builder(
            rowCount: items.length,
            rowKey: (i) => i,
            itemExtent: 40,
            navigation: const MzTableNavigation.cells(),
            editing: MzTableEditing(onEdit: (_) {}),
            columns: [
              MzColumn(
                id: 'name',
                width: const MzColumnWidth.fixed(160),
                text: (i) => items[i].name,
                editor: textEditor,
              ),
              MzColumn(
                id: 'done',
                width: const MzColumnWidth.fixed(120),
                type: MzColumnType.boolean(
                  value: (i) => items[i].done,
                  editable: true,
                ),
              ),
              MzColumn(
                id: 'due',
                width: const MzColumnWidth.fixed(160),
                type: MzColumnType.date(
                  value: (i) => items[i].due,
                  editable: true,
                ),
              ),
            ],
          ),
        ),
      );

      testWidgets('a text editor is a decorated field', (tester) async {
        await pumpApp(
          tester,
          table(style: const MzCellEditorStyle(fillColor: Color(0xffeeeeee))),
        );
        await tapCell(tester, 0, 'name');
        await tester.sendKeyEvent(LogicalKeyboardKey.f2);
        await tester.pumpAndSettle();
        final decorator = tester.widget<InputDecorator>(
          find.ancestor(
            of: find.byType(EditableText),
            matching: find.byType(InputDecorator),
          ),
        );
        expect(decorator.decoration.fillColor, const Color(0xffeeeeee));
        expect(decorator.isFocused, isTrue);
      });

      testWidgets('decoratedEditors has the last word', (tester) async {
        await pumpApp(
          tester,
          MzMaterialTableSlots.decoratedEditors(
            decorationBuilder: (context, kind, decoration) =>
                decoration.copyWith(hintText: 'kind ${kind.name}'),
            child: table(),
          ),
        );
        await tapCell(tester, 0, 'name');
        await tester.sendKeyEvent(LogicalKeyboardKey.f2);
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<InputDecorator>(find.byType(InputDecorator))
              .decoration
              .hintText,
          'kind text',
        );
      });

      testWidgets('the yes / no editor is a Material checkbox', (tester) async {
        await pumpApp(tester, table());
        await tapCell(tester, 0, 'done');
        await tester.sendKeyEvent(LogicalKeyboardKey.f2);
        await tester.pumpAndSettle();
        expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
      });
    });

    // The choice editor's list as Material's menu panel
    // (MzMaterialTableSlots.choicePicker), ported from the legacy choice
    // menu cases.
    group('the choice menu under MzMaterialTableTheme', () {
      late List<MzCellEditEvent> events;

      Future<void> open(WidgetTester tester, String value) async {
        events = [];
        await pumpApp(
          tester,
          MzMaterialTableTheme(
            child: MzTable.builder(
              rowCount: 1,
              rowKey: (i) => i,
              itemExtent: editRowHeight,
              navigation: const MzTableNavigation.cells(),
              editing: MzTableEditing(onEdit: events.add),
              columns: [
                MzColumn(
                  id: 'v',
                  width: const MzColumnWidth.fixed(editColumnWidth),
                  type: MzColumnType.choice<String>(
                    value: (_) => value,
                    options: const ['a', 'b', 'c'],
                    labelOf: (v) => 'option $v',
                    editable: true,
                  ),
                ),
              ],
            ),
          ),
        );
        await tapCell(tester, 0, 'v');
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
      }

      Object? picked() => events.whereType<MzCellEditEnd>().single.value;

      testWidgets('opens on the current option, arrows move it', (
        tester,
      ) async {
        await open(tester, 'b');
        expect(find.byType(MzMaterialMenuPanel), findsOneWidget);
        expect(find.text('option a'), findsOneWidget);
        // The current option has the focus: Down and Enter pick the next.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(picked(), 'c');
        expect(find.byType(MzMaterialMenuPanel), findsNothing);
      });

      testWidgets('without a current option the first one has the focus', (
        tester,
      ) async {
        await open(tester, 'z');
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(picked(), 'a');
      });
    });
  });

  group('scrollbar', () {
    testWidgets("both scrollbars are Material's, under the app's theme", (
      tester,
    ) async {
      await _pump(
        tester,
        const MzTableScrollbars(thumbVisibility: true),
        app: const ScrollbarThemeData(crossAxisMargin: 5),
      );
      expect(find.byType(Scrollbar), findsNWidgets(2));
      expect(_painters(tester).map((p) => p.crossAxisMargin), [5, 5]);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets("a table's style is the scrollbar's alone", (tester) async {
      await _pump(
        tester,
        const MzTableScrollbars(
          thumbVisibility: true,
          style: MzScrollbarStyle(crossAxisMargin: 6),
        ),
        app: const ScrollbarThemeData(minThumbLength: 30),
      );
      for (final scrollbar in tester.widgetList<Scrollbar>(
        find.byType(Scrollbar),
      )) {
        final bar = tester.element(find.byWidget(scrollbar));
        expect(ScrollbarTheme.of(bar).crossAxisMargin, 6);
        expect(ScrollbarTheme.of(bar).minThumbLength, 30, reason: "the app's");
      }
      // The content keeps the app's theme.
      expect(ScrollbarTheme.of(_cell).crossAxisMargin, isNull);
      expect(_painters(tester).map((p) => p.crossAxisMargin), [6, 6]);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets("a table's builder wins over the Material scrollbar", (
      tester,
    ) async {
      final axes = <Axis>[];
      await _pump(
        tester,
        MzTableScrollbars(
          builder: (context, details) {
            axes.add(details.axis);
            return RawScrollbar(
              controller: details.controller,
              notificationPredicate: details.notificationPredicate,
              child: details.child,
            );
          },
        ),
      );
      expect(find.byType(Scrollbar), findsNothing);
      expect(axes.toSet(), {Axis.vertical, Axis.horizontal});
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets(
      'thumbVisibility: false with trackVisibility: true does not assert',
      (tester) async {
        await _pump(
          tester,
          const MzTableScrollbars(
            thumbVisibility: false,
            trackVisibility: true,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(Scrollbar), findsNWidgets(2));

        // Style thumbVisibility: false with style trackVisibility: true.
        await _pump(
          tester,
          const MzTableScrollbars(
            style: MzScrollbarStyle(
              thumbVisibility: WidgetStatePropertyAll(false),
              trackVisibility: WidgetStatePropertyAll(true),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Style thumbVisibility: false with top-level trackVisibility: true.
        await _pump(
          tester,
          const MzTableScrollbars(
            trackVisibility: true,
            style: MzScrollbarStyle(
              thumbVisibility: WidgetStatePropertyAll(false),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Top-level thumbVisibility: false with ambient trackVisibility: true.
        await _pump(
          tester,
          const MzTableScrollbars(thumbVisibility: false),
          app: const ScrollbarThemeData(
            trackVisibility: WidgetStatePropertyAll(true),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );
  });

  group('theme', () {
    const extension = MzTableThemeExtension(
      MzTableThemeData(toggleTheme: MzTableToggleThemeData(indent: 7)),
    );

    testWidgets('the core table reads no Material theme', (tester) async {
      final (data, slots) = await _resolve(
        tester,
        wrap: (child) => MaterialApp(
          theme: ThemeData(extensions: const [extension]),
          home: child,
        ),
      );
      expect(data.toggleTheme.indent, isNot(7));
      expect(slots, isNull);
    });

    testWidgets('MzMaterialTableTheme gives the Material slots and the '
        'extension', (tester) async {
      final (data, slots) = await _resolve(
        tester,
        wrap: (child) => MaterialApp(
          theme: ThemeData(extensions: const [extension]),
          builder: MzMaterialTableTheme.builder,
          home: child,
        ),
      );
      expect(data.toggleTheme.indent, 7);
      expect(slots?.columnMenuBuilder, MzMaterialTableSlots.columnMenu);
      expect(slots?.tooltipBuilder, MzMaterialTableSlots.tooltip);
      expect(slots?.showDatePicker, MzMaterialTableSlots.showDatePicker);
    });

    testWidgets('an app theme and slots above it win over the Material looks', (
      tester,
    ) async {
      final (data, slots) = await _resolve(
        tester,
        wrap: (child) => MaterialApp(
          theme: ThemeData(extensions: const [extension]),
          builder: (context, child) => MzTableTheme(
            data: const MzTableThemeData(
              toggleTheme: MzTableToggleThemeData(indent: 9),
            ),
            child: MzTableSlots(
              columnMenuBuilder: _own,
              child: MzMaterialTableTheme(child: child!),
            ),
          ),
          home: child,
        ),
      );
      expect(data.toggleTheme.indent, 9);
      expect(slots?.columnMenuBuilder, _own);
      expect(slots?.tooltipBuilder, MzMaterialTableSlots.tooltip);
    });

    testWidgets('slots merged below it win too, keeping the rest', (
      tester,
    ) async {
      final (_, slots) = await _resolve(
        tester,
        wrap: (child) => MaterialApp(
          builder: MzMaterialTableTheme.builder,
          home: MzTableSlots.merge(columnMenuBuilder: _own, child: child),
        ),
      );
      expect(slots?.columnMenuBuilder, _own);
      expect(slots?.showDatePicker, MzMaterialTableSlots.showDatePicker);
    });

    test('the extension lerps its table theme', () {
      const a = MzTableThemeExtension(
        MzTableThemeData(
          cellTheme: MzTableCellThemeData(
            color: WidgetStatePropertyAll(Color(0xff000000)),
          ),
        ),
      );
      const b = MzTableThemeExtension(
        MzTableThemeData(
          cellTheme: MzTableCellThemeData(
            color: WidgetStatePropertyAll(Color(0xffffffff)),
          ),
        ),
      );
      expect(
        a.lerp(b, 0.5).data.cellTheme.colorFor(MzTableState.dirty),
        Color.lerp(const Color(0xff000000), const Color(0xffffffff), 0.5),
      );
      expect(a.lerp(null, 0.5), same(a));
      expect(a.copyWith().data, same(a.data));
      expect(
        a,
        const MzTableThemeExtension(
          MzTableThemeData(
            cellTheme: MzTableCellThemeData(
              color: WidgetStatePropertyAll(Color(0xff000000)),
            ),
          ),
        ),
      );
    });

    testWidgets(
      'MzMaterialTableTheme diagnostics and MzMaterialMenuPanel disabled item '
      'coverage',
      (tester) async {
        const theme = MzMaterialTableTheme(child: SizedBox.shrink());
        expect(theme.toDiagnosticsNode().toStringDeep(), isNotEmpty);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MzMaterialMenuPanel(
                sections: [
                  [
                    (label: 'Disabled', enabled: false, onChosen: () {}),
                    (label: 'Enabled', enabled: true, onChosen: () {}),
                  ],
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Disabled'), findsOneWidget);
        expect(find.text('Enabled'), findsOneWidget);
      },
    );

    testWidgets(
      'MzTableThemeExtension hashCode, dark tooltip fallback, and disabled '
      'popup menu labelTextStyle',
      (tester) async {
        const ext1 = MzTableThemeExtension(MzTableThemeData());
        const ext2 = MzTableThemeExtension(MzTableThemeData());
        expect(ext1.hashCode, ext2.hashCode);

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              brightness: Brightness.dark,
              popupMenuTheme: PopupMenuThemeData(
                labelTextStyle: WidgetStateProperty.resolveWith(
                  (s) => TextStyle(
                    color: s.contains(WidgetState.disabled)
                        ? Colors.grey
                        : Colors.white,
                  ),
                ),
              ),
            ),
            home: MzMaterialTableTheme(
              child: Builder(
                builder: (context) {
                  final slots = MzTableSlots.maybeOf(context)!;
                  return Column(
                    children: [
                      slots.tooltipBuilder!(context, 'Dark tip'),
                      slots.columnMenuBuilder!(
                        context,
                        MzColumnMenuDetails(
                          column: MzColumn(
                            id: 'a',
                            title: 'A',
                            text: (_) => '',
                          ),
                          position: Offset.zero,
                          sections: const [
                            [
                              MzColumnMenuItem(
                                MzColumnMenuAction.sortAscending,
                                'Off',
                                enabled: false,
                              ),
                            ],
                          ],
                          onChosen: (_) {},
                          hide: () {},
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Dark tip'), findsOneWidget);
        expect(find.text('Off'), findsOneWidget);
      },
    );

    testWidgets(
      'MzMaterialTableTheme works with MaterialApp, derives tokens, and opens '
      'filter dialog cleanly',
      (tester) async {
        const seed = Color(0xff0f766e);
        final appTheme = ThemeData(colorSchemeSeed: seed);
        late MzTableTokens resolvedTokens;
        late BuildContext capturedContext;

        await tester.pumpWidget(
          MaterialApp(
            theme: appTheme,
            builder: MzMaterialTableTheme.builder,
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  capturedContext = context;
                  resolvedTokens = MzTableTokens.of(context);
                  return const SizedBox.expand();
                },
              ),
            ),
          ),
        );

        expect(resolvedTokens.colors.primary, appTheme.colorScheme.primary);
        expect(
          resolvedTokens,
          mzTableTokensFromMaterial(Theme.of(capturedContext)),
        );

        // Open the Material filter dialog (contains InkWell/Material widgets)
        // under standard flutter/material.dart Scaffold without throwing.
        unawaited(
          MzMaterialTableSlots.showFilterDialog(
            capturedContext,
            MzColumnFilterDetails(
              column: _columns.first,
              title: 'Filter A',
              query: '',
              values: const ['Alpha', 'Beta'],
              checked: const <Object?>{},
              format: (v) => '$v',
              onChanged: (_) {},
              counts: const {'Alpha': 2, 'Beta': 1},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Alpha'), findsOneWidget);
        expect(find.text('Beta'), findsOneWidget);
        expect(tester.takeException(), isNull);
        Navigator.of(capturedContext).pop();
        await tester.pumpAndSettle();
      },
    );

    group('mzCellStyleFromInputDecoration (0.3.0)', () {
      testWidgets(
        'converts OutlineInputBorder, UnderlineInputBorder, InputBorder.none, '
        'fill/hover/disabled states, and theme defaults to Canvas MzCellStyle',
        (tester) async {
          late MzCellStyle defaultStyle;
          late MzCellStyle outlineStyle;
          late MzCellStyle underlineFilledStyle;
          late MzCellStyle noneHoverOnlyStyle;
          late MzCellStyle themeDefaultFillStyle;

          const fillCol = Color(0xFFF1F5F9);
          const disabledFill = Color(0xFFE2E8F0);
          const hoverCol = Color(0x14000000);
          const borderCol = Color(0xFF94A3B8);
          const focusedCol = Color(0xFF2563EB);
          const disabledCol = Color(0xFFCBD5E1);

          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(
                inputDecorationTheme: const InputDecorationTheme(
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                ),
              ),
              home: Builder(
                builder: (context) {
                  defaultStyle = mzCellStyleFromInputDecoration(context);
                  outlineStyle = mzCellStyleFromInputDecoration(
                    context,
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: WidgetStateColor.resolveWith(
                        (states) => states.contains(WidgetState.disabled)
                            ? disabledFill
                            : fillCol,
                      ),
                      hoverColor: hoverCol,
                      enabledBorder: const OutlineInputBorder(
                        borderRadius: BorderRadius.all(Radius.circular(8)),
                        borderSide: BorderSide(color: borderCol),
                      ),
                      focusedBorder: const OutlineInputBorder(
                        borderRadius: BorderRadius.all(Radius.circular(8)),
                        borderSide: BorderSide(color: focusedCol, width: 2),
                      ),
                      disabledBorder: const OutlineInputBorder(
                        borderRadius: BorderRadius.all(Radius.circular(8)),
                        borderSide: BorderSide(color: disabledCol),
                      ),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                  );
                  underlineFilledStyle = mzCellStyleFromInputDecoration(
                    context,
                    decoration: const InputDecoration(
                      filled: true,
                      border: UnderlineInputBorder(borderSide: BorderSide.none),
                    ),
                  );
                  noneHoverOnlyStyle = mzCellStyleFromInputDecoration(
                    context,
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      hoverColor: hoverCol,
                    ),
                  );
                  themeDefaultFillStyle = mzCellStyleFromInputDecoration(
                    context,
                    decoration: const InputDecoration(border: InputBorder.none),
                  );
                  return MzTableTheme.merge(
                    data: MzTableThemeData(
                      cellTheme: MzTableCellThemeData(
                        editableCellStyle: outlineStyle,
                      ),
                    ),
                    child: MzTable.builder(
                      rowCount: 2,
                      rowKey: (i) => i,
                      editing: MzTableEditing(onEdit: (_) {}),
                      columns: [
                        MzColumn(
                          id: 'name',
                          title: 'Name',
                          text: (i) => 'Row $i',
                          editor: (context, cell, draft) =>
                              MzCellTextEditor(cell: cell, draft: draft),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);

          // 1. Default decoration inherits UnderlineInputBorder & padding.
          expect(defaultStyle.border!.resolve(const {}), isA<Border>());
          expect(
            (defaultStyle.border!.resolve(const {})! as Border).top,
            BorderSide.none,
          );
          expect(
            defaultStyle.padding,
            const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          );
          expect(
            defaultStyle.cursor!.resolve(const {}),
            SystemMouseCursors.text,
          );

          // 2. OutlineInputBorder maps radius, enabled/focused/hover/disabled
          //    borders, WidgetStateColor fill, alpha-blended hover, padding.
          expect(
            outlineStyle.borderRadius,
            const BorderRadius.all(Radius.circular(8)),
          );
          expect(outlineStyle.background!.resolve(const {}), fillCol);
          expect(
            outlineStyle.background!.resolve({WidgetState.disabled}),
            disabledFill,
          );
          expect(
            outlineStyle.background!.resolve({WidgetState.hovered}),
            Color.alphaBlend(hoverCol, fillCol),
          );
          expect(
            outlineStyle.border!.resolve(const {}),
            Border.all(color: borderCol),
          );
          expect(
            outlineStyle.border!.resolve({WidgetState.focused}),
            Border.all(color: focusedCol, width: 2),
          );
          expect(
            outlineStyle.border!.resolve({WidgetState.hovered}),
            Border.all(color: focusedCol, width: 2),
          );
          expect(
            outlineStyle.border!.resolve({WidgetState.disabled}),
            Border.all(color: disabledCol),
          );
          expect(
            outlineStyle.padding,
            const EdgeInsets.symmetric(horizontal: 6),
          );

          // 3. Filled UnderlineInputBorder with BorderSide.none falls back to
          //    theme outline color and surfaceContainerHighest fill.
          expect(underlineFilledStyle.background!.resolve(const {}), isNotNull);
          expect(underlineFilledStyle.borderRadius, isNotNull);
          final underlineBorder =
              underlineFilledStyle.border!.resolve(const {})! as Border;
          expect(underlineBorder.bottom, isNot(BorderSide.none));
          expect(underlineBorder.top, BorderSide.none);

          // 4. InputBorder.none produces null border & null radius; standalone
          //    hoverColor still maps into background.
          expect(noneHoverOnlyStyle.border, isNull);
          expect(noneHoverOnlyStyle.borderRadius, isNull);
          expect(
            noneHoverOnlyStyle.background!.resolve({WidgetState.hovered}),
            hoverCol,
          );
          expect(themeDefaultFillStyle.border, isNull);
          expect(themeDefaultFillStyle.background, isNull);
        },
      );
    });
  });
}

final List<MzColumn> _columns = [
  for (final id in ['a', 'b', 'c'])
    MzColumn(
      id: id,
      title: id.toUpperCase(),
      width: const MzColumnWidth.fixed(150),
      text: (r) => '$id$r',
    ),
];

Future<void> _pumpMaterial(WidgetTester tester, Widget table) async {
  tester.view
    ..physicalSize = const Size(800, 600)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      builder: MzMaterialTableTheme.builder,
      home: Scaffold(body: table),
    ),
  );
}

Future<void> _rightClickHeader(WidgetTester tester, Object id) async {
  final row = renderRow(tester, headerRow());
  await tester.tapAt(
    row.localToGlobal(row.debugCellRects[id]!.center),
    buttons: kSecondaryButton,
  );
  await tester.pumpAndSettle();
}

// --- Helpers from mz_material_table_slots_editors_test.dart ---
const _side = BorderSide(color: Color(0xff112233), width: 2);
const _focused = UnderlineInputBorder();
const _error = OutlineInputBorder(
  borderSide: BorderSide(color: Color(0xffff0000)),
);

Future<BuildContext> _context(WidgetTester tester) async {
  late BuildContext context;
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (c) {
          context = c;
          return const SizedBox();
        },
      ),
    ),
  );
  return context;
}

// --- Helpers from mz_material_table_slots_scrollbar_test.dart ---
final List<MzColumn> _m2Columns = [
  for (var c = 0; c < 8; c++)
    MzColumn(
      id: 'c$c',
      width: const MzColumnWidth.fixed(100),
      text: (i) => 'r$i-c$c',
    ),
];

late BuildContext _cell;

Future<void> _pump(
  WidgetTester tester,
  MzTableScrollbars scrollbars, {
  ScrollbarThemeData app = const ScrollbarThemeData(),
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(scrollbarTheme: app),
      builder: MzMaterialTableTheme.builder,
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 400,
          height: 300,
          child: MzTableTheme.merge(
            data: MzTableThemeData(scrollbars: scrollbars),
            child: MzTable.builder(
              rowCount: 40,
              rowKey: (i) => i,
              columns: [
                MzColumn(
                  id: 'w',
                  width: const MzColumnWidth.fixed(100),
                  cellBuilder: (context, _) {
                    _cell = context;
                    return const SizedBox();
                  },
                ),
                ..._m2Columns,
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

List<ScrollbarPainter> _painters(WidgetTester tester) => [
  for (final box in tester.allRenderObjects.whereType<RenderCustomPaint>())
    if (box.foregroundPainter case final ScrollbarPainter painter) painter,
];

// --- Helpers from mz_material_table_slots_theme_test.dart ---
Widget _own(BuildContext context, MzColumnMenuDetails details) =>
    const SizedBox();

Future<(MzTableThemeData, MzTableSlots?)> _resolve(
  WidgetTester tester, {
  required Widget Function(Widget child) wrap,
}) async {
  late MzTableThemeData data;
  MzTableSlots? slots;
  await tester.pumpWidget(
    wrap(
      Builder(
        builder: (context) {
          data = MzTableTheme.of(context);
          slots = MzTableSlots.maybeOf(context);
          return const SizedBox();
        },
      ),
    ),
  );
  return (data, slots);
}
