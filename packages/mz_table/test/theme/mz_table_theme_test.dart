// Consolidated tests for theme/mz_table_theme_test.dart.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/theme/mz_table_theme.dart' show MzTableThemeCache;

import '../support/table_harness.dart';

// ---- core (mz_table_theme_test.dart) ----
// MzTableTheme: DataTableTheme's shape. `of` merges the token defaults and
// the nearest theme with no cache (blueprint §2.18); `merge` adds to the
// theme in scope; routes keep it through InheritedTheme.

// ---- lerp (mz_table_theme_lerp_test.dart) ----
// A theme animation (AnimatedTheme, a theme switch) ends on lerp(a, b, 1),
// not on b itself: the table must then hold exactly the target theme. A
// sub-theme that only one side sets used to end as an empty or faded-out
// copy instead of null (a transparent pin shadow still painted, an empty
// row theme that is not equal to none), so the animated theme never equalled
// its target.

const _red = Color(0xffff0000);

/// Expects [lerp] to give [a] at 0 and [b] at 1, both ways round.
void _expectEnds<T>(T? a, T? b, T? Function(T?, T?, double) lerp) {
  expect(lerp(a, b, 0), a, reason: 'starts at a');
  expect(lerp(a, b, 1), b, reason: 'ends at b');
  expect(lerp(b, a, 0), b, reason: 'starts at b');
  expect(lerp(b, a, 1), a, reason: 'ends at a');
}

// ---- table (mz_table_theme_table_test.dart) ----
// MzTableThemeData and MzTableTheme on the table: heights, decorations and
// text styles from the theme, the surface's fill, the nearest theme, a
// captured theme in routes, lerp and density, and the tokens the table
// provides its rows.
//
// The port of test/legacy/theme/mz_table_theme_test.dart (rows by index;
// what the rows paint is read from them). Parts that wait for their stage:
//
//  * the selected row of "heights, decorations and text styles", "the sort
//    icon uses the theme", "selected and focused rows are painted without
//    a theme": selection, sorting and the cursor (stages 2 and 3);
//  * "MzTableTheme.merge merges over outer themes and the extension" and
//    the extension half of "a table theme reaches dialogs":
//    MzTableThemeExtension and MzMaterialTableTheme (material.dart,
//    stage 7);
//  * the MzCheckboxStyle lerp (stage 2), the resize theme and slots
//    descriptions (stages 6 and 7).
//
// Rewritten to the contract (blueprint §2.18, R12: MzTableTheme.of merges
// with no cache; the table's State keeps the resolved theme's identity):
//
//  * "MzTableTheme.of allocates once per theme combination" and "mergeMemo
//    returns the same theme for the same style": two reads are equal
//    themes; the identity is the State's, pinned by
//    table/mz_sliver_table_test.dart ("the same inputs update no row
//    (R12)");
//  * "one MzTableTheme over two token sets keeps a stable theme per
//    subtree": each subtree reads its own token set under the one theme.

const _header = Color(0xff111111);
const _row = Color(0xff222222);
const _selected = Color(0xff333333);
const _surface = Color(0xff444444);

List<MzColumnNode> _columns() => [
  MzColumn(
    id: 'a',
    width: const MzColumnWidth.fixed(100),
    headerBuilder: (_) => const Text('A'),
    cellBuilder: (_, v) => Text('a${v.row}'),
  ),
];

Widget _rows(int count) =>
    MzTable.builder(rowCount: count, rowKey: (i) => i, columns: _columns());

const _theme = MzTableThemeData(
  color: _surface,
  dataRowHeight: 30,
  rowTextStyle: WidgetStatePropertyAll(TextStyle(fontSize: 11)),
  headerTheme: MzTableRowThemeData(
    height: 50,
    decoration: MzRowDecoration(color: _header),
    textStyle: TextStyle(fontSize: 17),
  ),
  rowDecoration: WidgetStateProperty.fromMap({
    WidgetState.selected: MzRowDecoration(color: _selected),
    WidgetState.any: MzRowDecoration(color: _row),
  }),
  headerCellTheme: MzTableHeaderCellThemeData(
    sortIconColor: Color(0xff00ff00),
    sortIconSize: 12,
  ),
);

Widget _host(Widget table, {MzTableThemeData theme = _theme}) => MaterialApp(
  home: Scaffold(
    body: MzTableTheme(
      data: theme,
      child: SizedBox(width: 300, height: 300, child: table),
    ),
  ),
);

void main() {
  group('core', () {
    testWidgets('of gives the token defaults with the nearest theme on top', (
      tester,
    ) async {
      late MzTableThemeData outside;
      late MzTableThemeData inside;
      MzTableThemeData? none;
      await tester.pumpWidget(
        Builder(
          builder: (context) {
            outside = MzTableTheme.of(context);
            none = MzTableTheme.maybeOf(context);
            return MzTableTheme(
              data: const MzTableThemeData(dataRowHeight: 30),
              child: Builder(
                builder: (context) {
                  inside = MzTableTheme.of(context);
                  return const SizedBox();
                },
              ),
            );
          },
        ),
      );
      expect(none, isNull);
      expect(outside, MzTableThemeData.fromTokens(MzTableTokens.fallback));
      expect(inside.rowHeight, 30);
      expect(inside.rowDecoration, outside.rowDecoration);
    });

    testWidgets('merge adds to the outer theme; an inner theme replaces it', (
      tester,
    ) async {
      late MzTableThemeData merged;
      late MzTableThemeData replaced;
      await tester.pumpWidget(
        MzTableTheme(
          data: const MzTableThemeData(dataRowHeight: 30),
          child: Column(
            children: [
              MzTableTheme.merge(
                data: const MzTableThemeData(elevation: 3),
                child: Builder(
                  builder: (context) {
                    merged = MzTableTheme.maybeOf(context)!;
                    return const SizedBox();
                  },
                ),
              ),
              MzTableTheme(
                data: const MzTableThemeData(elevation: 5),
                child: Builder(
                  builder: (context) {
                    replaced = MzTableTheme.maybeOf(context)!;
                    return const SizedBox();
                  },
                ),
              ),
            ],
          ),
        ),
      );
      expect(merged.dataRowHeight, 30);
      expect(merged.elevation, 3);
      expect(replaced.dataRowHeight, isNull);
      expect(replaced.elevation, 5);
    });

    testWidgets('capture carries the theme into another subtree', (
      tester,
    ) async {
      late CapturedThemes captured;
      await tester.pumpWidget(
        MzTableTheme(
          data: const MzTableThemeData(dataRowHeight: 33),
          child: Builder(
            builder: (context) {
              captured = InheritedTheme.capture(from: context, to: null);
              return const SizedBox();
            },
          ),
        ),
      );
      late MzTableThemeData inRoute;
      await tester.pumpWidget(
        captured.wrap(
          Builder(
            builder: (context) {
              inRoute = MzTableTheme.of(context);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(inRoute.rowHeight, 33);
    });
  });
  group('lerp', () {
    group('sub-theme lerps end at their targets', () {
      test('MzTableRowThemeData', () {
        const row = MzTableRowThemeData(
          height: 40,
          textStyle: TextStyle(fontSize: 12),
          decoration: MzRowDecoration(color: _red),
        );
        _expectEnds<MzTableRowThemeData>(row, null, MzTableRowThemeData.lerp);
        _expectEnds<MzTableRowThemeData>(
          row,
          const MzTableRowThemeData(height: 60),
          MzTableRowThemeData.lerp,
        );
        // Midway the text fades.
        expect(MzTableRowThemeData.lerp(row, null, 0.5), isNotNull);
      });

      test('MzHeaderLabelStyle', () {
        const label = MzHeaderLabelStyle(sorted: TextStyle(fontSize: 10));
        _expectEnds<MzHeaderLabelStyle>(label, null, MzHeaderLabelStyle.lerp);
        _expectEnds(
          label,
          const MzHeaderLabelStyle(hovered: TextStyle(fontSize: 20)),
          MzHeaderLabelStyle.lerp,
        );
      });

      test('MzPinShadow', () {
        const shadow = MzPinShadow(width: 8);
        _expectEnds<MzPinShadow>(shadow, null, MzPinShadow.lerp);
        _expectEnds<MzPinShadow>(
          shadow,
          const MzPinShadow(color: _red),
          MzPinShadow.lerp,
        );
        // Midway it fades out.
        final mid = MzPinShadow.lerp(shadow, null, 0.5)!;
        expect(mid.color.a, closeTo(shadow.color.a / 2, 0.01));
      });

      test('MzCellStyle', () {
        final style = MzCellStyle.from(
          background: _red,
          textStyle: const TextStyle(fontSize: 12),
        );
        _expectEnds<MzCellStyle>(style, null, MzCellStyle.lerp);
        _expectEnds<MzCellStyle>(
          style,
          MzCellStyle.from(background: _red),
          MzCellStyle.lerp,
        );
      });

      test('MzRowDecoration', () {
        const decoration = MzRowDecoration(
          color: _red,
          border: Border(bottom: BorderSide()),
        );
        _expectEnds<MzRowDecoration>(decoration, null, MzRowDecoration.lerp);
        _expectEnds(
          decoration,
          const MzRowDecoration(color: Color(0xff00ff00)),
          MzRowDecoration.lerp,
        );
        final mid = MzRowDecoration.lerp(decoration, null, 0.5)!;
        expect(mid.color!.a, closeTo(0.5, 0.01));
      });

      test('the lerps that already switched at the midpoint', () {
        const border = MzTableBorder(row: BorderSide(width: 2));
        _expectEnds<MzTableBorder>(border, null, MzTableBorder.lerp);
        _expectEnds<MzTableBorder>(
          border,
          const MzTableBorder(),
          MzTableBorder.lerp,
        );
        final cell = MzCellStyle.from(background: _red);
        _expectEnds<MzCellStyle>(cell, null, MzCellStyle.lerp);
        _expectEnds<MzCellStyle>(cell, MzCellStyle.from(), MzCellStyle.lerp);
      });
    });

    group('MzTableThemeData.lerp ends at its target', () {
      final light = MzTableThemeData.fromTokens(MzTableTokens.fallback);
      final dark = MzTableThemeData.fromTokens(MzTableTokens.fallbackDark);
      const plain = MzTableThemeData();
      for (final (name, theme) in [
        ('light', light),
        ('dark', dark),
        (
          'pin shadow',
          const MzTableThemeData(
            pinTheme: MzTablePinThemeData(shadow: MzPinShadow(width: 8)),
          ),
        ),
        (
          'header labels',
          const MzTableThemeData(
            headerCellTheme: MzTableHeaderCellThemeData(
              labelStyle: MzHeaderLabelStyle(sorted: TextStyle(fontSize: 9)),
            ),
          ),
        ),
        ('row theme', const MzTableThemeData(dataRowHeight: 40)),
        (
          'border',
          const MzTableThemeData(border: MzTableBorder(row: BorderSide())),
        ),
      ]) {
        test('$name and a plain theme', () {
          _expectEnds(theme, plain, (a, b, t) => a!.lerp(b, t));
          expect(theme.lerp(plain, 1).hashCode, plain.hashCode);
        });
      }
      test('light and dark', () {
        _expectEnds(light, dark, (a, b, t) => a!.lerp(b, t));
      });
    });
  });
  group('table', () {
    test('copyWith and equality', () {
      final copy = _theme.copyWith(
        headerCellTheme: _theme.headerCellTheme.copyWith(sortIconSize: 20),
      );
      expect(copy.headerCellTheme.sortIconSize, 20);
      expect(copy.dataRowHeight, _theme.dataRowHeight);
      expect(_theme.copyWith(), _theme);
      expect(copy == _theme, isFalse);
    });

    testWidgets('heights, decorations and text styles come from the theme', (
      tester,
    ) async {
      await tester.pumpWidget(_host(_rows(2)));
      double? fontSize(String text) => tester
          .renderObject<RenderParagraph>(find.text(text))
          .text
          .style
          ?.fontSize;
      expect(fontSize('A'), 17);
      expect(fontSize('a0'), 11);
      expect(
        tester.getTopLeft(find.text('a1')).dy -
            tester.getTopLeft(find.text('a0')).dy,
        30,
      );
      expect(tester.renderObject(headerRow()), paints..rect(color: _header));
      expect(tester.renderObject(dataRow(0)), paints..rect(color: _row));
      expect(tester.renderObject(dataRow(1)), paints..rect(color: _row));
    });

    // Split from the test above: the theme surface (MzTableThemeData.color,
    // shape, elevation) around the box table.
    testWidgets("the surface's fill under the rows", (tester) async {
      await tester.pumpWidget(_host(_rows(2)));
      expect(find.byType(MzTable), paints..rect(color: _surface));
    });

    testWidgets('style wins over the inherited theme', (tester) async {
      await tester.pumpWidget(
        _host(
          MzTableTheme(
            data: const MzTableThemeData(dataRowHeight: 44),
            child: _rows(2),
          ),
        ),
      );
      expect(
        tester.getTopLeft(find.text('a1')).dy -
            tester.getTopLeft(find.text('a0')).dy,
        44,
      );
    });

    test('a row decoration for one state keeps the others of the theme '
        'under it', () {
      const tokens = MzTableTokens.fallback;
      const mine = MzRowDecoration(color: Color(0xff123456));
      final theme = MzTableThemeData.fromTokens(tokens).merge(
        const MzTableThemeData(
          rowDecoration: WidgetStateProperty.fromMap({
            WidgetState.selected: mine,
          }),
        ),
      );
      expect(theme.rowDecorationFor(WidgetState.selected), mine);
      expect(
        theme.rowDecorationFor(WidgetState.hovered)?.color,
        tokens.colors.hover,
      );
      expect(theme.rowDecorationFor(WidgetState.dragged), isNull);
    });

    test('tokens derive selected and focused row decorations', () {
      const tokens = MzTableTokens.fallback;
      final theme = MzTableThemeData.fromTokens(tokens);
      expect(
        theme.rowDecorationFor(WidgetState.selected)?.color,
        tokens.colors.selection,
      );
      expect(
        theme.rowDecorationFor(WidgetState.focused)?.color,
        tokens.colors.focus,
      );
      expect(theme.rowDecorationFor(WidgetState.focused)?.border, isNotNull);
    });

    testWidgets('the nearest MzTableTheme replaces an outer one', (
      tester,
    ) async {
      late MzTableThemeData resolved;
      await tester.pumpWidget(
        MaterialApp(
          home: MzTableTheme(
            data: const MzTableThemeData(
              headerCellTheme: MzTableHeaderCellThemeData(focusColor: _header),
            ),
            child: MzTableTheme(
              data: const MzTableThemeData(
                headerCellTheme: MzTableHeaderCellThemeData(
                  sortIconColor: _selected,
                ),
              ),
              child: Builder(
                builder: (context) {
                  resolved = MzTableTheme.of(context);
                  return const SizedBox();
                },
              ),
            ),
          ),
        ),
      );
      expect(resolved.headerCellTheme.sortIconColor, _selected);
      expect(resolved.headerCellTheme.focusColor, isNot(_header));
    });

    testWidgets('captured MzTableTheme survives InheritedTheme.capture', (
      tester,
    ) async {
      late BuildContext inner;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MzTableTheme(
            data: const MzTableThemeData(
              toggleTheme: MzTableToggleThemeData(indent: 1),
            ),
            child: child!,
          ),
          home: MzTableTheme(
            data: const MzTableThemeData(
              toggleTheme: MzTableToggleThemeData(indent: 2),
            ),
            child: Builder(
              builder: (c) {
                inner = c;
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      MzTableThemeData? inDialog;
      unawaited(
        showDialog<void>(
          context: inner,
          builder: (c) {
            inDialog = MzTableTheme.of(c);
            return const SizedBox();
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(inDialog!.toggleTheme.indent, 2);
    });

    testWidgets('a table theme reaches dialogs opened from the table', (
      tester,
    ) async {
      MzTableThemeData? inDialog;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 300,
              height: 300,
              child: MzTableTheme.merge(
                data: const MzTableThemeData(
                  toggleTheme: MzTableToggleThemeData(indent: 3),
                ),
                child: MzTable.builder(
                  rowCount: 2,
                  rowKey: (i) => i,
                  columns: [
                    MzColumn(
                      id: 'a',
                      width: const MzColumnWidth.fixed(100),
                      cellBuilder: (context, v) => TextButton(
                        onPressed: () => showDialog<void>(
                          context: context,
                          builder: (c) {
                            inDialog = MzTableTheme.of(c);
                            return const SizedBox();
                          },
                        ),
                        child: Text('open${v.row}'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open0'));
      await tester.pumpAndSettle();
      expect(inDialog!.toggleTheme.indent, 3);
    });

    testWidgets('MzTableTheme.of gives equal themes for one combination', (
      tester,
    ) async {
      final seen = <MzTableThemeData>[];
      await tester.pumpWidget(
        MaterialApp(
          home: MzTableTheme.merge(
            data: const MzTableThemeData(
              headerCellTheme: MzTableHeaderCellThemeData(
                sortIconSize: 30,
                sortIconColor: _selected,
              ),
            ),
            child: Builder(
              builder: (context) {
                seen
                  ..add(MzTableTheme.of(context))
                  ..add(MzTableTheme.of(context));
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      expect(seen, hasLength(2));
      expect(seen[0], seen[1]);
      expect(seen[0].headerCellTheme.sortIconSize, 30);
      expect(seen[0].headerCellTheme.sortIconColor, _selected);
    });

    testWidgets('one MzTableTheme over two token sets gives each its own', (
      tester,
    ) async {
      final light = <MzTableThemeData>[];
      final dark = <MzTableThemeData>[];
      Widget reader(List<MzTableThemeData> into) => Builder(
        builder: (context) {
          into.add(MzTableTheme.of(context));
          return const SizedBox();
        },
      );
      Widget app() => MaterialApp(
        home: MzTableTheme(
          data: const MzTableThemeData(
            headerCellTheme: MzTableHeaderCellThemeData(sortIconSize: 30),
          ),
          child: Column(
            children: [
              MzTableTheme.merge(
                data: const MzTableThemeData(tokens: MzTableTokens.fallback),
                child: reader(light),
              ),
              MzTableTheme.merge(
                data: const MzTableThemeData(
                  tokens: MzTableTokens.fallbackDark,
                ),
                child: reader(dark),
              ),
            ],
          ),
        ),
      );
      await tester.pumpWidget(app());
      await tester.pumpWidget(app()); // new Builders: both read again
      expect(light, hasLength(2));
      expect(dark, hasLength(2));
      expect(light[0], light[1]);
      expect(dark[0], dark[1]);
      expect(light[0] == dark[0], isFalse);
      expect(light[0].headerCellTheme.sortIconSize, 30);
      expect(dark[0].headerCellTheme.sortIconSize, 30);
    });

    test('lerp keeps row height', () {
      const a = MzTableThemeData(dataRowHeight: 40);
      expect(
        a.lerp(const MzTableThemeData(), .5).rowHeight,
        greaterThanOrEqualTo(40),
      );
      expect(a.lerp(const MzTableThemeData(), .4).rowHeight, 40);
      expect(
        a.lerp(const MzTableThemeData(), .6).rowHeight,
        MzTableThemeData.defaultRowHeight,
      );
      const b = MzTableThemeData(dataRowHeight: 60);
      expect(a.lerp(b, .5).rowHeight, 50);
      expect(
        const MzTableThemeData(toggleTheme: MzTableToggleThemeData(indent: 20))
            .lerp(const MzTableThemeData(), .25)
            .toggleTheme
            .indent,
        20,
      );
    });

    test('sub-themes lerp', () {
      const side = BorderSide(width: 2);
      final border = MzTableBorder.lerp(
        const MzTableBorder(row: BorderSide.none),
        const MzTableBorder(row: side),
        .5,
      )!;
      expect(border.row!.width, closeTo(1, 1e-9));
      final labels = MzHeaderLabelStyle.lerp(
        const MzHeaderLabelStyle(sorted: TextStyle(fontSize: 10)),
        const MzHeaderLabelStyle(sorted: TextStyle(fontSize: 20)),
        .5,
      )!;
      expect(labels.sorted!.fontSize, 15);
      expect(
        MzTableRowThemeData.lerp(
          const MzTableRowThemeData(height: 10),
          const MzTableRowThemeData(height: 30),
          .5,
        )!.height,
        20,
      );
    });

    test('the standard density is the default', () {
      expect(
        const MzTableThemeData()
            .withDensity(MzTableDensity.standard)
            .headerTheme!
            .height,
        MzTableThemeData.defaultRowHeight,
      );
      expect(
        const MzTableThemeData().withDensity(MzTableDensity.standard).rowHeight,
        const MzTableThemeData().rowHeight,
      );
      expect(
        const MzTableThemeData()
            .withDensity(MzTableDensity.standard)
            .headerHeight,
        const MzTableThemeData().headerHeight,
      );
    });

    test('theme values describe themselves', () {
      final description = const MzTableThemeData(
        dataRowHeight: 30,
        headerCellTheme: MzTableHeaderCellThemeData(sortIconSize: 12),
      ).toString();
      expect(description, contains('sortIconSize: 12.0'));
      expect(description, contains('dataRowHeight: 30.0'));
    });

    testWidgets('defaults apply without a theme', (tester) async {
      await tester.pumpWidget(
        MaterialApp(home: SizedBox(width: 300, height: 300, child: _rows(2))),
      );
      expect(
        tester.getTopLeft(find.text('a1')).dy -
            tester.getTopLeft(find.text('a0')).dy,
        MzTableThemeData.defaultRowHeight,
      );
    });

    testWidgets('the table provides its tokens to its rows (one lookup)', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MzMaterialTableTheme(
            child: SizedBox(width: 300, height: 300, child: _rows(2)),
          ),
        ),
      );
      final cell = tester.element(find.text('a0'));
      expect(
        cell.dependOnInheritedWidgetOfExactType<MzTableTheme>()?.data.tokens,
        mzTableTokensFromMaterial(Theme.of(cell)),
      );
    });

    test('density presets set row, header and group heights', () {
      final theme = const MzTableThemeData().withDensity(
        MzTableDensity.compact,
      );
      expect((theme.rowHeight, theme.headerHeight), (28.0, 32.0));
      expect(theme.groupTheme?.height, 28);
    });

    testWidgets(
      'MzTableTheme.debugFillProperties and MzTableThemeCache memoization',
      (tester) async {
        const widget = MzTableTheme(
          data: MzTableThemeData(dataRowHeight: 44),
          child: SizedBox(),
        );
        final props = DiagnosticPropertiesBuilder();
        widget.debugFillProperties(props);
        expect(props.properties.map((p) => p.name), contains('dataRowHeight'));

        final cache = MzTableThemeCache();
        late MzTableThemeData first;
        late MzTableThemeData second;
        late MzTableThemeData afterChange;
        var rowHeight = 42.0;
        late StateSetter rebuild;
        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return MzTableTheme(
                  data: MzTableThemeData(dataRowHeight: rowHeight),
                  child: Builder(
                    builder: (inner) {
                      final r = cache.resolve(inner);
                      if (rowHeight == 42) {
                        first = r;
                        second = cache.resolve(inner);
                      } else {
                        afterChange = r;
                      }
                      return const SizedBox();
                    },
                  ),
                );
              },
            ),
          ),
        );
        expect(identical(first, second), isTrue);
        expect(first.rowHeight, 42);
        rebuild(() => rowHeight = 56);
        await tester.pump();
        expect(afterChange.rowHeight, 56);
        expect(identical(first, afterChange), isFalse);
      },
    );

    testWidgets(
      'paint-only theme update on same rebuild as cellFormat or MzTableStyle '
      'layout/style change preserves padding, alignment, textStyle, and '
      'column highlight',
      (tester) async {
        const green = Color(0xff00aa00);
        const blue = Color(0xff0044cc);
        const black = Color(0xff000000);
        const white = Color(0xffffffff);
        var changed = false;
        var stripe = const Color(0xfff1f5f9);
        var rowTextColor = black;
        var highlighted = false;
        late StateSetter rebuild;

        final columns = [
          MzColumn(
            id: 'painted',
            width: const MzColumnWidth.fixed(180),
            text: (i) => 'P$i',
            cellFormat: (_) => MzCellStyle(
              padding: EdgeInsets.only(left: changed ? 28 : 4),
              alignment: changed ? Alignment.centerRight : Alignment.centerLeft,
              textStyle: WidgetStatePropertyAll(
                TextStyle(
                  fontWeight: changed ? FontWeight.w700 : FontWeight.w400,
                  color: changed ? green : black,
                ),
              ),
            ),
          ),
          MzColumn(
            id: 'widget',
            width: const MzColumnWidth.fixed(180),
            cellBuilder: (_, v) => Text('W${v.row}'),
            cellFormat: (_) => MzCellStyle(
              padding: EdgeInsets.only(left: changed ? 28 : 4),
              alignment: changed ? Alignment.centerRight : Alignment.centerLeft,
              textStyle: WidgetStateProperty.resolveWith((states) {
                if (MzTableState.columnHighlighted.isSatisfiedBy(states)) {
                  return const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: blue,
                  );
                }
                return TextStyle(
                  fontWeight: changed ? FontWeight.w700 : FontWeight.w400,
                  color: changed ? green : black,
                );
              }),
            ),
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return MzTableTheme(
                    data: MzTableThemeData(
                      stripeDecoration: MzRowDecoration(color: stripe),
                      rowTextStyle: WidgetStatePropertyAll(
                        TextStyle(color: rowTextColor),
                      ),
                    ),
                    child: SizedBox(
                      width: 400,
                      height: 240,
                      child: MzTable.builder(
                        rowCount: 2,
                        rowKey: (i) => i,
                        columns: columns,
                        style: MzTableStyle(
                          column: (id) => id == 'widget'
                              ? MzColumnStyle(highlighted: highlighted)
                              : null,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );

        final initialPaintedLeft = renderRow(
          tester,
          dataRow(0),
        ).debugTextRects['painted']!.left;
        final initialWidgetLeft = tester.getTopLeft(find.text('W0')).dx;
        expect(
          DefaultTextStyle.of(tester.element(find.text('W0'))).style.fontWeight,
          FontWeight.w400,
        );
        expect(
          DefaultTextStyle.of(tester.element(find.text('W0'))).style.color,
          black,
        );

        // 1. Paint-only stripeDecoration change on the exact same rebuild as
        // cellFormat padding + alignment + textStyle change.
        rebuild(() {
          stripe = const Color(0xffe2e8f0);
          changed = true;
        });
        await tester.pump();

        expect(
          renderRow(tester, dataRow(0)).debugTextRects['painted']!.left,
          greaterThan(initialPaintedLeft + 20),
        );
        expect(
          tester.getTopLeft(find.text('W0')).dx,
          greaterThan(initialWidgetLeft + 20),
        );
        expect(
          DefaultTextStyle.of(tester.element(find.text('W0'))).style.fontWeight,
          FontWeight.w700,
        );
        expect(
          DefaultTextStyle.of(tester.element(find.text('W0'))).style.color,
          green,
        );

        // 2. Paint-only stripeDecoration change on the exact same rebuild as
        // MzTableStyle.column highlighted toggle on a widget cell.
        rebuild(() {
          stripe = const Color(0xffcbd5e1);
          highlighted = true;
        });
        await tester.pump();

        expect(
          DefaultTextStyle.of(tester.element(find.text('W0'))).style.color,
          blue,
        );

        // 3. Paint-only theme text color change (rowTextStyle black -> white)
        // on the exact same rebuild as cellFormat padding/alignment/weight
        // reverting back.
        rebuild(() {
          rowTextColor = white;
          highlighted = false;
          changed = false;
        });
        await tester.pump();

        expect(
          renderRow(tester, dataRow(0)).debugTextRects['painted']!.left,
          initialPaintedLeft,
        );
        expect(tester.getTopLeft(find.text('W0')).dx, initialWidgetLeft);
        expect(
          DefaultTextStyle.of(tester.element(find.text('W0'))).style.fontWeight,
          FontWeight.w400,
        );
      },
    );
  });
}
