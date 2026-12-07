import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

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
  });
}
