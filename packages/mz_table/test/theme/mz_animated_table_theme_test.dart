import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';

void main() {
  group('MzAnimatedTableTheme', () {
    testWidgets('interpolates theme data smoothly in a non-Material app', (
      tester,
    ) async {
      final observedHeights = <double?>[];
      final observedColors = <Color?>[];
      var ended = 0;

      const lightTheme = MzTableThemeData(
        dataRowHeight: 40,
        headerTheme: MzTableRowThemeData(height: 44),
        toggleTheme: MzTableToggleThemeData(
          guideColor: Color(0xffcbd5e1),
          guideStrokeWidth: 1,
          guides: MzTreeGuides.solid(color: Color(0xffcbd5e1), strokeWidth: 1),
        ),
      );
      const darkTheme = MzTableThemeData(
        dataRowHeight: 60,
        headerTheme: MzTableRowThemeData(height: 64),
        toggleTheme: MzTableToggleThemeData(
          guideColor: Color(0xff2563eb),
          guideStrokeWidth: 3,
          guides: MzTreeGuides.rounded(
            color: Color(0xff2563eb),
            strokeWidth: 3,
          ),
        ),
      );

      Widget app(MzTableThemeData data) => Directionality(
        textDirection: TextDirection.ltr,
        child: MzAnimatedTableTheme(
          data: data,
          onEnd: () => ended++,
          child: Builder(
            builder: (context) {
              final theme = MzTableTheme.of(context);
              observedHeights.add(theme.dataRowHeight);
              observedColors.add(theme.toggleTheme.guideColor);
              return SizedBox(
                width: 300,
                height: 200,
                child: MzTable.builder(
                  rowCount: 2,
                  rowKey: (i) => i,
                  columns: [
                    MzColumn(
                      id: 'name',
                      width: const MzColumnWidth.fixed(180),
                      text: (i) => 'Row $i',
                    ),
                  ],
                  treeAt: (i) => i == 0
                      ? const MzTreeNode(
                          depth: 0,
                          hasChildren: true,
                          expanded: true,
                        )
                      : const MzTreeNode(
                          depth: 1,
                          hasChildren: false,
                          expanded: false,
                          isLastSibling: true,
                        ),
                  tree: const MzTableTree(),
                ),
              );
            },
          ),
        ),
      );

      await tester.pumpWidget(app(lightTheme));
      expect(observedHeights.last, 40);
      expect(observedColors.last, const Color(0xffcbd5e1));

      await tester.pumpWidget(app(darkTheme));
      await tester.pump(const Duration(milliseconds: 100));
      expect(observedHeights.last, closeTo(50, 0.5));
      expect(
        observedColors.last,
        Color.lerp(const Color(0xffcbd5e1), const Color(0xff2563eb), 0.5),
      );
      expect(ended, 0);

      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 16));
      expect(observedHeights.last, 60);
      expect(observedColors.last, const Color(0xff2563eb));
      expect(ended, 1);
    });

    testWidgets(
      'animates Material light/dark + density smoothly without leaks',
      (tester) async {
        final observed = <MzTableThemeData>[];
        var isDark = false;

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) {
              final tokens = isDark
                  ? MzTableTokens.fallbackDark
                  : MzTableTokens.fallback;
              final theme = MzTableThemeData.fromTokens(tokens).withDensity(
                isDark ? MzTableDensity.compact : MzTableDensity.comfortable,
              );
              return MaterialApp(
                home: MzAnimatedTableTheme(
                  data: theme,
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeInOut,
                  child: Column(
                    children: [
                      TextButton(
                        onPressed: () => setState(() => isDark = !isDark),
                        child: const Text('Toggle'),
                      ),
                      Expanded(
                        child: Builder(
                          builder: (ctx) {
                            observed.add(MzTableTheme.of(ctx));
                            return MzTable.builder(
                              rowCount: 2,
                              rowKey: (i) => i,
                              columns: [
                                MzColumn(
                                  id: 'name',
                                  width: const MzColumnWidth.fixed(180),
                                  text: (i) => 'Node $i',
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );

        expect(observed.last.rowHeight, 52);
        await tester.tap(find.text('Toggle'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        expect(observed.last.rowHeight, inExclusiveRange(28, 52));
        await tester.pumpAndSettle();
        expect(observed.last.rowHeight, 28);
      },
    );

    test('debugFillProperties reports data, curve and duration', () {
      const widget = MzAnimatedTableTheme(
        data: MzTableThemeData(dataRowHeight: 42),
        duration: Duration(milliseconds: 150),
        curve: Curves.easeIn,
        child: SizedBox.shrink(),
      );
      final builder = DiagnosticPropertiesBuilder();
      widget.debugFillProperties(builder);
      expect(
        builder.properties.map((p) => p.name),
        containsAll(['data', 'duration', 'curve']),
      );
    });

    test(
      'MzTableThemeDataTween.lerp is null-safe when begin or end is null',
      () {
        const target = MzTableThemeData(
          dataRowHeight: 48,
          color: Color(0xff112233),
        );
        expect(
          () => MzTableThemeDataTween(end: target).lerp(0.5),
          returnsNormally,
        );
        expect(
          () => MzTableThemeDataTween(begin: target).lerp(0.5),
          returnsNormally,
        );
        expect(MzTableThemeDataTween().lerp(0.5), const MzTableThemeData());
        expect(MzTableThemeDataTween(end: target).lerp(1), target);
      },
    );

    test(
      'MzTableThemeData.lerp smoothly interpolates decorations and text',
      () {
        const a = MzTableThemeData(
          stripeDecoration: MzRowDecoration(color: Color(0xff000000)),
          headerTheme: MzTableRowThemeData(
            decoration: MzRowDecoration(color: Color(0xff000000)),
          ),
          rowDecoration: WidgetStatePropertyAll(
            MzRowDecoration(color: Color(0xff000000)),
          ),
          rowTextStyle: WidgetStatePropertyAll(
            TextStyle(color: Color(0xff000000)),
          ),
        );
        const b = MzTableThemeData(
          stripeDecoration: MzRowDecoration(color: Color(0xffffffff)),
          headerTheme: MzTableRowThemeData(
            decoration: MzRowDecoration(color: Color(0xffffffff)),
          ),
          rowDecoration: WidgetStatePropertyAll(
            MzRowDecoration(color: Color(0xffffffff)),
          ),
          rowTextStyle: WidgetStatePropertyAll(
            TextStyle(color: Color(0xffffffff)),
          ),
        );
        final q = a.lerp(b, 0.25);
        final expected = Color.lerp(
          const Color(0xff000000),
          const Color(0xffffffff),
          0.25,
        );
        expect(q.stripeDecoration?.color, expected);
        expect(q.headerTheme?.decoration?.color, expected);
        expect(q.rowDecoration?.resolve(const {})?.color, expected);
        expect(q.rowTextStyle?.resolve(const {})?.color, expected);
      },
    );

    testWidgets(
      'paint-only and light/dark token transitions repaint without row relayout',
      (tester) async {
        final light = MzTableThemeData.fromTokens(MzTableTokens.fallback);
        final dark = MzTableThemeData.fromTokens(MzTableTokens.fallbackDark);
        // Same layout metrics across light <-> dark token transition.
        expect(light.equalsLayoutForRows(dark), isTrue);
        expect(light.equalsLayoutForRows(light.lerp(dark, 0.5)), isTrue);
        expect(light.equalsPaintTextForRows(light.lerp(dark, 0.5)), isFalse);

        var isDark = false;
        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) => Directionality(
              textDirection: TextDirection.ltr,
              child: MzAnimatedTableTheme(
                data: isDark ? dark : light,
                child: Column(
                  children: [
                    GestureDetector(
                      onTap: () => setState(() => isDark = !isDark),
                      child: const Text('Switch'),
                    ),
                    Expanded(
                      child: MzTable.builder(
                        rowCount: 3,
                        rowKey: (i) => i,
                        columns: [
                          MzColumn(
                            id: 'name',
                            width: const MzColumnWidth.fixed(180),
                            text: (i) => 'Row $i',
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        final state = tester.state(find.byType(MzAnimatedTableTheme));
        final props = DiagnosticPropertiesBuilder();
        state.debugFillProperties(props);
        expect(
          props.properties.any((p) => p.value is MzTableThemeDataTween),
          isTrue,
        );

        await tester.tap(find.text('Switch'));
        await tester.pump();
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          expect(tester.takeException(), isNull);
        }
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'paint-only theme text color updates restyle cellBuilder widget cells '
      'for both rowTextStyle and cellStyle.textStyle',
      (tester) async {
        const black = Color(0xff000000);
        const white = Color(0xffffffff);
        final columns = [
          MzColumn(
            id: 'widget',
            width: const MzColumnWidth.fixed(160),
            cellBuilder: (context, cell) => Text('Widget ${cell.row}'),
          ),
          MzColumn(
            id: 'painted',
            width: const MzColumnWidth.fixed(160),
            text: (i) => 'Painted $i',
          ),
        ];

        for (final useCellStyle in [false, true]) {
          var isDark = false;
          late StateSetter rebuild;
          MzTableThemeData themeFor({required bool dark}) {
            final color = dark ? white : black;
            return useCellStyle
                ? MzTableThemeData(
                    cellStyle: MzCellStyle(
                      textStyle: WidgetStatePropertyAll(
                        TextStyle(color: color),
                      ),
                    ),
                  )
                : MzTableThemeData(
                    rowTextStyle: WidgetStatePropertyAll(
                      TextStyle(color: color),
                    ),
                  );
          }

          final table = MzTable.builder(
            rowCount: 2,
            rowKey: (i) => i,
            columns: columns,
          );

          await tester.pumpWidget(
            Directionality(
              textDirection: TextDirection.ltr,
              child: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return MzTableTheme(
                    data: themeFor(dark: isDark),
                    child: SizedBox(width: 340, height: 200, child: table),
                  );
                },
              ),
            ),
          );

          Color? widgetTextColor() => DefaultTextStyle.of(
            tester.element(find.text('Widget 0')),
          ).style.color;

          expect(widgetTextColor(), black);
          expect(
            tester
                .renderObject<RenderParagraph>(find.text('Widget 0'))
                .text
                .style
                ?.color,
            black,
          );

          rebuild(() => isDark = true);
          await tester.pump();

          expect(
            widgetTextColor(),
            white,
            reason:
                'cellBuilder DefaultTextStyle must update on paint-only '
                '${useCellStyle ? 'cellStyle.textStyle' : 'rowTextStyle'} '
                'theme change',
          );
          expect(
            tester
                .renderObject<RenderParagraph>(find.text('Widget 0'))
                .text
                .style
                ?.color,
            white,
          );
        }
      },
    );

    testWidgets(
      'MzAnimatedTableTheme smoothly restyles cellBuilder widget cells '
      'during paint-only text color transitions',
      (tester) async {
        const black = Color(0xff000000);
        const white = Color(0xffffffff);
        final columns = [
          MzColumn(
            id: 'widget',
            width: const MzColumnWidth.fixed(180),
            cellBuilder: (context, cell) => Text('Anim ${cell.row}'),
          ),
        ];
        final table = MzTable.builder(
          rowCount: 2,
          rowKey: (i) => i,
          columns: columns,
        );
        var isDark = false;
        late StateSetter rebuild;

        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return MzAnimatedTableTheme(
                  data: MzTableThemeData(
                    rowTextStyle: WidgetStatePropertyAll(
                      TextStyle(color: isDark ? white : black),
                    ),
                  ),
                  child: SizedBox(width: 240, height: 200, child: table),
                );
              },
            ),
          ),
        );

        Color? colorNow() => DefaultTextStyle.of(
          tester.element(find.text('Anim 0')),
        ).style.color;

        expect(colorNow(), black);
        rebuild(() => isDark = true);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(colorNow(), Color.lerp(black, white, 0.5));
        await tester.pumpAndSettle();
        expect(colorNow(), white);
      },
    );

    testWidgets(
      'selecting row 0 under constant rowTextStyle then switching theme '
      '(paint-only) to state-dependent rowTextStyle styles selected row 0 '
      'in both painted and cellBuilder cells',
      (tester) async {
        const white = Color(0xffffffff);
        const red = Color(0xffff0000);
        const constantTheme = MzTableThemeData(
          rowTextStyle: WidgetStatePropertyAll(TextStyle(color: white)),
        );
        final stateTheme = MzTableThemeData(
          rowTextStyle: WidgetStateProperty.resolveWith(
            (states) => TextStyle(
              color: states.contains(WidgetState.selected) ? red : white,
            ),
          ),
        );
        expect(constantTheme.equalsLayoutForRows(stateTheme), isTrue);
        expect(constantTheme.equalsPaintTextForRows(stateTheme), isFalse);

        final columns = [
          MzColumn(
            id: 'painted',
            width: const MzColumnWidth.fixed(160),
            text: (i) => 'Painted $i',
          ),
          MzColumn(
            id: 'widget',
            width: const MzColumnWidth.fixed(160),
            cellBuilder: (context, cell) => Text('Widget ${cell.row}'),
          ),
        ];

        for (final animated in [false, true]) {
          var selected = MzSelectedRows.none;
          var useStateTheme = false;
          late StateSetter rebuild;

          await tester.pumpWidget(
            Directionality(
              textDirection: TextDirection.ltr,
              child: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  final data = useStateTheme ? stateTheme : constantTheme;
                  final table = SizedBox(
                    width: 340,
                    height: 200,
                    child: MzTable.builder(
                      rowCount: 2,
                      rowKey: (i) => i,
                      columns: columns,
                      selection: MzTableSelection.rows(
                        selected: selected,
                        onChanged: (_) {},
                      ),
                    ),
                  );
                  return animated
                      ? MzAnimatedTableTheme(data: data, child: table)
                      : MzTableTheme(data: data, child: table);
                },
              ),
            ),
          );

          List<RenderMzTableRow> dataRows() => tester
              .renderObjectList<RenderMzTableRow>(find.byType(RawMzTableRow))
              .where((r) => r.role == MzTableRowRole.data)
              .toList();

          Color? paintedColorOf(int row) =>
              dataRows()[row].windowCells.first.textStyle?.color;

          Color? widgetColorOf(int row) => DefaultTextStyle.of(
            tester.element(find.text('Widget $row')),
          ).style.color;

          expect(paintedColorOf(0), white);
          expect(widgetColorOf(0), white);

          // Step 1: select row 0 while theme has constant rowTextStyle (no
          // relayout occurs, so _rowStates must still stay fresh).
          rebuild(() => selected = const MzSelectedRows({0}));
          await tester.pump();
          expect(dataRows()[0].laidOutStates, contains(WidgetState.selected));
          expect(paintedColorOf(0), white);
          expect(widgetColorOf(0), white);

          // Step 2: paint-only theme switch to state-dependent rowTextStyle.
          rebuild(() => useStateTheme = true);
          await tester.pump();
          if (animated) {
            await tester.pump(const Duration(milliseconds: 100));
            final mid = Color.lerp(white, red, 0.5);
            expect(paintedColorOf(0), mid);
            expect(widgetColorOf(0), mid);
            expect(paintedColorOf(1), white);
            expect(widgetColorOf(1), white);
            await tester.pumpAndSettle();
          }

          expect(
            paintedColorOf(0),
            red,
            reason: 'selected row 0 painted cell must reflect state theme',
          );
          expect(
            widgetColorOf(0),
            red,
            reason: 'selected row 0 widget cell must reflect state theme',
          );
          expect(
            tester
                .renderObject<RenderParagraph>(find.text('Widget 0'))
                .text
                .style
                ?.color,
            red,
          );
          expect(paintedColorOf(1), white);
          expect(widgetColorOf(1), white);
        }
      },
    );

    testWidgets(
      'under default theme, row selection and row focus immediately update '
      'state-dependent MzCellStyle.textStyle on cellBuilder and painted cells',
      (tester) async {
        const black = Color(0xff000000);
        const red = Color(0xffff0000);
        const green = Color(0xff00aa00);
        final stateCellStyle = MzCellStyle(
          textStyle: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return const TextStyle(color: red);
            }
            if (states.contains(WidgetState.focused)) {
              return const TextStyle(color: green);
            }
            return const TextStyle(color: black);
          }),
        );
        final columns = [
          MzColumn(
            id: 'painted',
            width: const MzColumnWidth.fixed(160),
            text: (i) => 'Painted $i',
            cellStyle: stateCellStyle,
          ),
          MzColumn(
            id: 'widget',
            width: const MzColumnWidth.fixed(160),
            cellBuilder: (context, cell) => Text('Widget ${cell.row}'),
            cellStyle: stateCellStyle,
          ),
        ];

        final controller = MzTableController();
        final focusNode = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focusNode.dispose);

        // Start with row 1 pre-selected to verify deselection also refreshes
        // painted cells back to unselected color (no stale laidOutStates).
        var selected = const MzSelectedRows({1});
        late StateSetter rebuild;

        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return SizedBox(
                  width: 340,
                  height: 200,
                  child: MzTable.builder(
                    rowCount: 2,
                    rowKey: (i) => i,
                    columns: columns,
                    controller: controller,
                    focusNode: focusNode,
                    navigation: const MzTableNavigation.rows(),
                    selection: MzTableSelection.rows(
                      selected: selected,
                      onChanged: (_) {},
                    ),
                  ),
                );
              },
            ),
          ),
        );

        List<RenderMzTableRow> dataRows() => tester
            .renderObjectList<RenderMzTableRow>(find.byType(RawMzTableRow))
            .where((r) => r.role == MzTableRowRole.data)
            .toList();

        Color? paintedColorOf(int row) =>
            dataRows()[row].windowCells.first.textStyle?.color;

        Color? widgetColorOf(int row) => DefaultTextStyle.of(
          tester.element(find.text('Widget $row')),
        ).style.color;

        expect(paintedColorOf(0), black);
        expect(widgetColorOf(0), black);
        expect(paintedColorOf(1), red);
        expect(widgetColorOf(1), red);

        // Select row 0 and deselect pre-selected row 1 under default theme.
        rebuild(() => selected = const MzSelectedRows({0}));
        await tester.pump();
        expect(widgetColorOf(0), red);
        expect(
          tester
              .renderObject<RenderParagraph>(find.text('Widget 0'))
              .text
              .style
              ?.color,
          red,
        );
        expect(paintedColorOf(0), red);
        expect(widgetColorOf(1), black);
        expect(paintedColorOf(1), black);

        // Deselect row 0 -> returns to black.
        rebuild(() => selected = MzSelectedRows.none);
        await tester.pump();
        expect(widgetColorOf(0), black);
        expect(paintedColorOf(0), black);

        // Focus row 0 in MzCellFocusMode.row -> immediately updates widget and
        // painted cells to green.
        focusNode.requestFocus();
        controller.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 'widget',
        );
        await tester.pump();
        expect(widgetColorOf(0), green);
        expect(
          tester
              .renderObject<RenderParagraph>(find.text('Widget 0'))
              .text
              .style
              ?.color,
          green,
        );
        expect(paintedColorOf(0), green);
        expect(widgetColorOf(1), black);

        // Move row focus to row 1 -> row 0 returns to black, row 1 turns green.
        controller.cursor.value = const MzCellPosition(
          row: 1,
          rowKey: 1,
          column: 'widget',
        );
        await tester.pump();
        expect(widgetColorOf(0), black);
        expect(paintedColorOf(0), black);
        expect(widgetColorOf(1), green);
        expect(paintedColorOf(1), green);
      },
    );
  });
}
