// Consolidated tests for theme/mz_table_theme_data_test.dart.

import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart'
    show mzTableThemeWithTextScale;

import '../support/table_harness.dart';

// ---- core (mz_table_theme_data_test.dart) ----
// MzTableThemeData: values only (blueprint §2.18). Defaults come from the
// design tokens; merge, density and copyWith keep the other fields.

// ---- cell (mz_table_theme_data_cell_test.dart) ----
// MzTableCellThemeData: the cells' looks, a value that merges field by
// field. The legacy file's painted cases return with the row render
// object.

// ---- cellTable (mz_table_theme_data_cell_table_test.dart) ----
// The theme's cell styles on the table: they apply where the columns set
// none, in the header too; a built cell fills its cell unless a cell style
// pads and aligns it like painted text.
//
// The 1:1 port of test/legacy/theme/mz_table_cell_theme_test.dart (rows by
// index).

final _cell = MzCellStyle.from(padding: const EdgeInsets.only(left: 12));
final _header = MzCellStyle.from(padding: const EdgeInsets.only(left: 30));
final _own = MzCellStyle.from(padding: const EdgeInsets.only(left: 4));

// ---- contrast (mz_table_theme_data_contrast_test.dart) ----
// The table theme's contrast (theme/mz_table_theme_data.dart,
// MzTableThemeData.fromTokens), ported from the legacy
// test/legacy/theme/mz_table_theme_contrast_test.dart (acceptance 2.0, item
// H4: light and dark themes): the theme derived from the neutral, Material
// and Cupertino looks, light and dark, gives tints that differ from the
// surface they paint on, a selection stronger than a hover, and rings,
// bars, checked boxes and outlines of at least 3:1 against every row fill
// (WCAG 2.1, 1.4.11 non-text contrast). Not ported: the header focus tint
// (the new table has no header focus), the text paragraphs (the new rows
// paint their text; the theme's text styles are the tokens'), the group
// panel's chips (stage 5) and the plain filter box hint (stage 4).

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

// ---- headerCell (mz_table_theme_data_header_cell_test.dart) ----
// MzTableHeaderCellThemeData: the look of the header's cells (their cell
// style, label styles, sort, filter and menu icons): copyWith, merge (cell
// and label styles merged) and lerp.

const _red = Color(0xFFFF0000);
const _blue = Color(0xFF0000FF);

// ---- row (mz_table_theme_data_row_test.dart) ----
// MzTableRowThemeData: the look of one kind of row (data, header, footer,
// band): copyWith, merge (the other's set fields on top, text styles
// merged) and lerp (a height only between two set heights).

const _rowRed = Color(0xFFFF0000);
const _rowBlue = Color(0xFF0000FF);

// ---- toggle (mz_table_theme_data_toggle_test.dart) ----
// MzTableToggleThemeData: the looks of the expand and collapse toggles of
// group and tree rows: copyWith, merge and lerp.

const _toggleRed = Color(0xFFFF0000);

// ---- tokens (mz_table_theme_data_tokens_test.dart) ----
// The table theme from design tokens: every colour from the tokens, their
// density, the neutral fallback, resolution without any theme, and lerp,
// copyWith and merge.
//
// The 1:1 port of test/legacy/theme/mz_table_theme_theming_test.dart's
// stage-1 cases. Left for their stages (ledger note): the drag theme
// (drop indicator, resize and reorder feedback: stage 6), the selection
// checkbox (stage 2), header sort
// icons from the token icon set (stage 2, sorting), the Material theme
// extension, theme slots and localizations (stage 7). The expand markers'
// state in semantics is rows/mz_row_details_test.dart's "a row with a
// detail panel opens it by semantics". Rewritten to the contract:
// "cached per tokens instance" is value equality (blueprint §1 R12 and
// §2.18: the static identity cache is gone; the table State keeps the
// resolved theme while its inputs are the same objects).

const _brand = Color(0xff00897b);
const _onBrand = Color(0xfffafafa);
const _danger = Color(0xffaa0044);

final _tokens = MzTableTokens(
  colors: MzTableColors.neutral.copyWith(
    primary: _brand,
    onPrimary: _onBrand,
    error: _danger,
  ),
);

/// The colour of the marks that must show at 3:1 (the fill handle, a
/// checked box): the brand, darkened toward the text colour in tenths
/// until it shows on every row fill. This teal needs it on a selected row.
final Color _brandMark = () {
  final colors = _tokens.colors;
  final selected = Color.alphaBlend(colors.selection, colors.surface);
  final focusedSelected = Color.alphaBlend(colors.focus, selected);
  final fills = [
    colors.surface,
    selected,
    focusedSelected,
    Color.alphaBlend(colors.hover, focusedSelected),
  ];
  double contrast(Color a, Color b) {
    final (x, y) = (a.computeLuminance(), b.computeLuminance());
    return ((x > y ? x : y) + 0.05) / ((x > y ? y : x) + 0.05);
  }

  for (var step = 1; step <= 10; step++) {
    final mark = Color.lerp(_brand, colors.onSurface, step / 10)!;
    if (fills.every((fill) => contrast(mark, fill) >= 3)) return mark;
  }
  throw StateError('no 3:1 shade');
}();

/// Pumps a probe under `wrap` and returns the table theme resolved there.
Future<MzTableThemeData> _resolve(
  WidgetTester tester,
  Widget Function(Widget child) wrap,
) async {
  late MzTableThemeData data;
  await tester.pumpWidget(
    wrap(
      Builder(
        builder: (context) {
          data = MzTableTheme.of(context);
          return const SizedBox();
        },
      ),
    ),
  );
  return data;
}

void main() {
  group('core', () {
    test('the token defaults fill the state looks and keep heights at 48', () {
      final theme = MzTableThemeData.fromTokens(MzTableTokens.fallback);
      expect(theme.rowHeight, MzTableThemeData.defaultRowHeight);
      expect(theme.headerHeight, 48);
      expect(theme.rowDecoration, isNotNull);
      expect(theme.pinTheme.shadow, isNotNull);
      // A value, made again on each call: the table keeps the one it
      // resolved (R12), so no cache stands behind it.
      expect(
        MzTableThemeData.fromTokens(MzTableTokens.fallback),
        isNot(same(theme)),
      );
      expect(MzTableThemeData.fromTokens(MzTableTokens.fallback), theme);
    });

    test('density sets the row, header and group heights', () {
      const plain = MzTableThemeData();
      final compact = plain.withDensity(MzTableDensity.compact);
      expect(compact.rowHeight, 28);
      expect(compact.headerHeight, 32);
      final comfortable = plain.withDensity(MzTableDensity.comfortable);
      expect(comfortable.rowHeight, 52);
      expect(comfortable.headerHeight, 56);
    });

    test('merge and copyWith keep what the other leaves unset', () {
      const a = MzTableThemeData(dataRowHeight: 30, elevation: 2);
      final merged = a.merge(const MzTableThemeData(elevation: 4));
      expect(merged.dataRowHeight, 30);
      expect(merged.elevation, 4);
      expect(a.copyWith(elevation: 6).dataRowHeight, 30);
      expect(a.merge(null), same(a));
    });
  });
  group('cell', () {
    test("merge takes the other theme's set fields", () {
      const a = MzTableCellThemeData(noteMarkerColor: Color(0xff000001));
      const b = MzTableCellThemeData(errorColor: Color(0xff000002));
      final merged = a.merge(b);
      expect(merged.noteMarkerColor, const Color(0xff000001));
      expect(merged.errorColor, const Color(0xff000002));
      expect(merged, a.merge(b));
    });
  });
  group('cellTable', () {
    testWidgets('theme cell decorations apply where columns set none', (
      tester,
    ) async {
      final columns = <MzColumnNode>[
        MzColumn(
          id: 'a',
          width: const MzColumnWidth.fixed(100),
          headerBuilder: (_) => const Text('ha'),
          cellBuilder: (_, v) => Text('a${v.row}'),
        ),
        MzColumn(
          id: 'b',
          width: const MzColumnWidth.fixed(100),
          cellStyle: _own,
          headerBuilder: (_) => const Text('hb'),
          cellBuilder: (_, v) => Text('b${v.row}'),
        ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 200,
              child: MzTableTheme(
                data: MzTableThemeData(
                  cellStyle: _cell,
                  headerCellTheme: MzTableHeaderCellThemeData(style: _header),
                ),
                child: MzTable.builder(
                  rowCount: 1,
                  rowKey: (i) => i,
                  columns: columns,
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.getTopLeft(find.text('a0')).dx, 12);
      expect(tester.getTopLeft(find.text('b0')).dx, 104);
      expect(tester.getTopLeft(find.text('ha')).dx, 30);
      // Columns with their own decoration keep it in the header too.
      expect(tester.getTopLeft(find.text('hb')).dx, 104);
    });

    // A built cell is the builder's own, as in a ListView.builder: no
    // padding or alignment unless a cell decoration gives them, which then
    // pads the painted text the same.
    testWidgets('a built cell fills its cell; a cell decoration pads and '
        'aligns it like painted text', (tester) async {
      Widget table(MzCellStyle? decoration) => MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 200,
            child: MzTable.builder(
              rowCount: 1,
              rowKey: (i) => i,
              columns: [
                MzColumn(
                  id: 'built',
                  width: const MzColumnWidth.fixed(100),
                  cellStyle: decoration,
                  cellBuilder: (_, v) => Text('b${v.row}'),
                ),
                MzColumn(
                  id: 'painted',
                  width: const MzColumnWidth.fixed(100),
                  cellStyle: decoration,
                  text: (i) => 'p$i',
                ),
              ],
            ),
          ),
        ),
      );

      await tester.pumpWidget(table(null));
      expect(tester.getTopLeft(find.text('b0')).dx, 0);
      expect(tester.getSize(find.text('b0')).width, 100);

      await tester.pumpWidget(
        table(
          MzCellStyle.from(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            alignment: AlignmentDirectional.centerEnd,
          ),
        ),
      );
      expect(tester.getTopRight(find.text('b0')).dx, 100 - 8);
    });
  });
  group('contrast', () {
    // Each look's tokens as an app of that look resolves them (a
    // CupertinoApp resolves systemBlue for its brightness).
    final looks = <String, Widget Function(Widget)>{
      'neutral light': (w) => MzTableTheme(
        data: const MzTableThemeData(tokens: MzTableTokens.fallback),
        child: w,
      ),
      'neutral dark': (w) => MzTableTheme(
        data: const MzTableThemeData(tokens: MzTableTokens.fallbackDark),
        child: w,
      ),
      'Material light': (w) => MaterialApp(
        theme: ThemeData(colorSchemeSeed: Colors.indigo),
        home: w,
      ),
      'Material dark': (w) => MaterialApp(
        theme: ThemeData(
          colorSchemeSeed: Colors.indigo,
          brightness: Brightness.dark,
        ),
        home: w,
      ),
      'Cupertino light': (w) => CupertinoApp(
        theme: const CupertinoThemeData(brightness: Brightness.light),
        home: w,
      ),
      'Cupertino dark': (w) => CupertinoApp(
        theme: const CupertinoThemeData(brightness: Brightness.dark),
        home: w,
      ),
    };

    // A11Y-9 (legacy/core/mz_table_semantics_focus_rings_test): a focused
    // row's ring over the focus tint on a selected row is 3:1 too, as the
    // focused cell's ring is (Cupertino's systemBlue was 2.71:1 there).
    for (final MapEntry(key: name, value: app) in looks.entries) {
      testWidgets('$name: the row focus ring is 3:1 on a selected row', (
        tester,
      ) async {
        late MzTableColors colors;
        await tester.pumpWidget(
          app(
            Builder(
              builder: (context) {
                colors = MzTableTokens.of(context).colors;
                return const SizedBox();
              },
            ),
          ),
        );
        final theme = MzTableThemeData.fromTokens(
          MzTableTokens(colors: colors),
        );
        final selected = Color.alphaBlend(
          theme.rowDecorationFor(WidgetState.selected)!.color!,
          colors.surface,
        );
        final focusedSelected = Color.alphaBlend(
          theme.rowDecorationFor(WidgetState.focused)!.color!,
          selected,
        );
        final ring =
            (theme.rowDecorationFor(WidgetState.focused)!.border! as Border)
                .top
                .color;
        // The control: the cell ring passes.
        expect(
          _contrast(theme.cellTheme.focusedBorder!.color, focusedSelected),
          greaterThanOrEqualTo(3),
        );
        expect(_contrast(ring, focusedSelected), greaterThanOrEqualTo(3));
      });
    }

    for (final MapEntry(key: name, value: app) in looks.entries) {
      testWidgets('[H4] $name: focus ring, selection and hover tints show', (
        tester,
      ) async {
        late MzTableColors colors;
        await tester.pumpWidget(
          app(
            Builder(
              builder: (context) {
                colors = MzTableTokens.of(context).colors;
                return const SizedBox();
              },
            ),
          ),
        );
        final theme = MzTableThemeData.fromTokens(
          MzTableTokens(colors: colors),
        );
        final surface = colors.surface;
        Color over(Color? tint) => Color.alphaBlend(tint!, surface);

        final selected = over(
          theme.rowDecorationFor(WidgetState.selected)!.color,
        );
        final hovered = over(
          theme.rowDecorationFor(WidgetState.hovered)!.color,
        );
        final focused = over(
          theme.rowDecorationFor(WidgetState.focused)!.color,
        );
        final ring =
            (theme.rowDecorationFor(WidgetState.focused)!.border! as Border)
                .top
                .color;

        expect(_contrast(hovered, surface), greaterThan(1.05), reason: 'hover');
        expect(
          _contrast(selected, surface),
          greaterThan(_contrast(hovered, surface)),
          reason: 'selection stronger than hover',
        );
        expect(_contrast(selected, surface), greaterThan(1.15));
        expect(_contrast(focused, surface), greaterThan(1.05), reason: 'focus');
        expect(
          _contrast(ring, surface),
          greaterThanOrEqualTo(3),
          reason: 'focus ring',
        );
        // A focused cell shows by a 2 px ring, a selected row by
        // a leading bar, an unchecked checkbox by its outline, each at 3:1
        // against the row (and the selected row's fill) in light and dark.
        final cellRing = theme.cellTheme.focusedBorder!;
        expect(cellRing.width, greaterThanOrEqualTo(2));
        expect(
          _contrast(
            cellRing.color,
            over(theme.cellTheme.colorFor(WidgetState.focused) ?? colors.focus),
          ),
          greaterThanOrEqualTo(3),
          reason: 'focused cell ring',
        );
        final bar =
            (theme.rowDecorationFor(WidgetState.selected)!.border!
                    as BorderDirectional)
                .start;
        expect(bar.width, greaterThanOrEqualTo(2));
        expect(
          _contrast(bar.color, selected),
          greaterThanOrEqualTo(3),
          reason: 'selected row bar',
        );
        final panel = theme.groupPanelTheme!;
        expect(
          _contrast(
            Color.alphaBlend(panel.textStyle!.color!, panel.decoration!.color!),
            panel.decoration!.color!,
          ),
          greaterThanOrEqualTo(4.5),
          reason: 'group panel text',
        );
        // Selected cells show by the range's outline at
        // 3:1 (their tint alone is under it).
        final range = theme.cellTheme.rangeBorder!;
        final cellFill = over(theme.cellTheme.colorFor(WidgetState.selected));
        expect(range.width, greaterThanOrEqualTo(2));
        expect(
          _contrast(Color.alphaBlend(range.color, cellFill), surface),
          greaterThanOrEqualTo(3),
          reason: 'selected cell outline',
        );
        final outline = theme.selectionCheckbox!.borderColor!;
        for (final row in [surface, selected]) {
          expect(
            _contrast(outline, row),
            greaterThanOrEqualTo(3),
            reason: 'checkbox outline',
          );
        }
        // Every mark that must show at 3:1 on a row (the rings, the selected
        // row's bar, a checked box, a range's outline, the fill handle) does
        // on every fill the row can have under it, the row the user is on
        // (focused, selected, hovered) included.
        final focusedSelected = Color.alphaBlend(
          theme.rowDecorationFor(WidgetState.focused)!.color!,
          selected,
        );
        final fills = {
          'surface': surface,
          'selected': selected,
          'focused': focused,
          'focused selected': focusedSelected,
          'hovered focused selected': Color.alphaBlend(
            theme.rowDecorationFor(WidgetState.hovered)!.color!,
            focusedSelected,
          ),
          'selected cell': cellFill,
        };
        final marks = {
          'row ring': ring,
          'cell ring': cellRing.color,
          'selected row bar': bar.color,
          'checked box': theme.selectionCheckbox!.activeColor!,
          'range outline': range.color,
          'fill handle': theme.cellTheme.fillHandleColor!,
        };
        expect({
          for (final mark in marks.entries)
            for (final fill in fills.entries)
              if (_contrast(mark.value, fill.value) < 3)
                '${mark.key} on ${fill.key}': _contrast(
                  mark.value,
                  fill.value,
                ).toStringAsFixed(2),
        }, isEmpty);
      });
    }
  });
  group('headerCell', () {
    const header = MzTableHeaderCellThemeData(
      labelStyle: MzHeaderLabelStyle(sorted: TextStyle(fontSize: 10)),
      sortIconColor: _red,
      sortIconSize: 16,
      filterIconSize: 14,
    );

    test('copyWith replaces only the given fields', () {
      final copy = header.copyWith(sortIconSize: 20);
      expect(copy.sortIconSize, 20);
      expect(copy.sortIconColor, _red);
      expect(copy.labelStyle, header.labelStyle);
      expect(header.copyWith(), header);
    });

    test(
      "merge puts the other's set fields on top and merges label styles",
      () {
        final merged = header.merge(
          const MzTableHeaderCellThemeData(
            labelStyle: MzHeaderLabelStyle(hovered: TextStyle(fontSize: 20)),
            sortIconColor: _blue,
          ),
        );
        expect(merged.sortIconColor, _blue);
        expect(merged.sortIconSize, 16);
        expect(
          merged.labelStyle,
          const MzHeaderLabelStyle(
            sorted: TextStyle(fontSize: 10),
            hovered: TextStyle(fontSize: 20),
          ),
        );
        expect(header.merge(null), same(header));
      },
    );

    test('lerp ends at its targets and moves between set values', () {
      const other = MzTableHeaderCellThemeData(sortIconSize: 24);
      expect(MzTableHeaderCellThemeData.lerp(header, other, 0), same(header));
      expect(MzTableHeaderCellThemeData.lerp(header, other, 1), same(other));
      final mid = MzTableHeaderCellThemeData.lerp(header, other, 0.5);
      expect(mid.sortIconSize, 20);
    });

    test('equal themes are ==, with equal hash codes', () {
      const other = MzTableHeaderCellThemeData(
        labelStyle: MzHeaderLabelStyle(sorted: TextStyle(fontSize: 10)),
        sortIconColor: _red,
        sortIconSize: 16,
        filterIconSize: 14,
      );
      expect(other, header);
      expect(other.hashCode, header.hashCode);
      expect(header.copyWith(menuIconSize: 9), isNot(header));
    });
  });
  group('row', () {
    const row = MzTableRowThemeData(
      height: 40,
      textStyle: TextStyle(fontSize: 12),
      decoration: MzRowDecoration(color: _rowRed),
    );

    test('copyWith replaces only the given fields', () {
      final copy = row.copyWith(height: 50);
      expect(copy.height, 50);
      expect(copy.textStyle, row.textStyle);
      expect(copy.decoration, row.decoration);
      expect(row.copyWith(), row);
    });

    test("merge puts the other's set fields on top and merges text", () {
      final merged = row.merge(
        const MzTableRowThemeData(
          decoration: MzRowDecoration(color: _rowBlue),
          textStyle: TextStyle(color: _rowBlue),
        ),
      );
      expect(merged.height, 40);
      expect(merged.decoration, const MzRowDecoration(color: _rowBlue));
      expect(merged.textStyle, const TextStyle(fontSize: 12, color: _rowBlue));
      expect(row.merge(null), same(row));
    });

    test('lerp moves a height only between two set heights', () {
      final mid = MzTableRowThemeData.lerp(
        row,
        const MzTableRowThemeData(height: 60),
        0.5,
      )!;
      expect(mid.height, 50);
      // An unset end keeps the set height instead of passing through zero.
      final unset = MzTableRowThemeData.lerp(
        row,
        const MzTableRowThemeData(),
        0.25,
      )!;
      expect(unset.height, 40);
      expect(MzTableRowThemeData.lerp(row, null, 0), same(row));
      expect(MzTableRowThemeData.lerp(null, row, 1), same(row));
    });

    test('equal themes are ==, with equal hash codes', () {
      const other = MzTableRowThemeData(
        height: 40,
        textStyle: TextStyle(fontSize: 12),
        decoration: MzRowDecoration(color: _rowRed),
      );
      expect(other, row);
      expect(other.hashCode, row.hashCode);
      expect(row.copyWith(height: 41), isNot(row));
    });
  });
  group('toggle', () {
    const toggle = MzTableToggleThemeData(
      indent: 16,
      iconColor: _toggleRed,
      iconSize: 20,
    );

    test('copyWith replaces only the given fields', () {
      final copy = toggle.copyWith(indent: 24);
      expect(copy.indent, 24);
      expect(copy.iconColor, _toggleRed);
      expect(copy.iconSize, 20);
      expect(toggle.copyWith(), toggle);
    });

    test("merge puts the other's set fields on top", () {
      final merged = toggle.merge(
        const MzTableToggleThemeData(
          labelPadding: EdgeInsets.all(4),
          iconSize: 12,
        ),
      );
      expect(merged.indent, 16);
      expect(merged.iconSize, 12);
      expect(merged.labelPadding, const EdgeInsets.all(4));
      expect(toggle.merge(null), same(toggle));
    });

    test('lerp ends at its targets and moves between set values', () {
      const other = MzTableToggleThemeData(indent: 32, iconSize: 10);
      expect(MzTableToggleThemeData.lerp(toggle, other, 0), same(toggle));
      expect(MzTableToggleThemeData.lerp(toggle, other, 1), same(other));
      final mid = MzTableToggleThemeData.lerp(toggle, other, 0.5);
      expect(mid.indent, 24);
      expect(mid.iconSize, 15);
    });

    test('equal themes are ==, with equal hash codes', () {
      const other = MzTableToggleThemeData(
        indent: 16,
        iconColor: _toggleRed,
        iconSize: 20,
      );
      expect(other, toggle);
      expect(other.hashCode, toggle.hashCode);
      expect(toggle.copyWith(iconSize: 21), isNot(toggle));
    });

    test('guide fields support copyWith, merge, lerp and equality', () {
      const a = MzTableToggleThemeData(
        guideColor: _toggleRed,
        guideHoverColor: Color(0xff00aa00),
        guideActiveColor: Color(0xff0000ff),
        guideStrokeWidth: 2,
        guides: MzTreeGuides.solid(color: _toggleRed, strokeWidth: 2),
        guideHighlight: MzTreeGuideHighlight(
          glowColor: _toggleRed,
          pulseLength: 0.2,
        ),
      );
      const b = MzTableToggleThemeData(
        guideColor: Color(0xff0000ff),
        guideHoverColor: Color(0xff00ff00),
        guideActiveColor: _toggleRed,
        guideStrokeWidth: 4,
        guides: MzTreeGuides.rounded(color: Color(0xff0000ff), strokeWidth: 4),
        guideHighlight: MzTreeGuideHighlight(
          effect: MzTreeGlowEffect.trace,
          glowColor: Color(0xff0000ff),
          pulseLength: 0.4,
        ),
      );
      final copied = a.copyWith(guideStrokeWidth: 3);
      expect(copied.guideStrokeWidth, 3);
      expect(copied.guideColor, _toggleRed);
      expect(copied.guideHighlight, a.guideHighlight);

      final merged = a.merge(
        const MzTableToggleThemeData(guideColor: Color(0xff222222)),
      );
      expect(merged.guideColor, const Color(0xff222222));
      expect(merged.guideStrokeWidth, 2);
      expect(merged.guideHighlight, a.guideHighlight);

      expect(MzTableToggleThemeData.lerp(a, b, 0), same(a));
      expect(MzTableToggleThemeData.lerp(a, b, 1), same(b));
      final mid = MzTableToggleThemeData.lerp(a, b, 0.5);
      expect(mid.guideStrokeWidth, 3);
      expect(mid.guideColor, Color.lerp(_toggleRed, b.guideColor, 0.5));
      expect(mid.guides?.strokeWidth, 3);
      expect(mid.guideHighlight?.pulseLength, closeTo(0.3, 1e-6));
      expect(
        mid.guideHighlight?.glowColor,
        Color.lerp(_toggleRed, const Color(0xff0000ff), 0.5),
      );
    });
  });
  group('tokens', () {
    group('MzTableThemeData.fromTokens', () {
      test('derives every former hard-coded colour from the tokens', () {
        final theme = MzTableThemeData.fromTokens(_tokens);
        expect(theme.cellTheme.fillHandleColor, _brandMark);
        expect(
          theme.cellTheme.colorFor(WidgetState.selected),
          _tokens.colors.selection,
        );
        expect(theme.cellTheme.errorColor, _danger);
        expect(theme.cellTheme.errorTextStyle?.color, _danger);
        expect(
          theme.cellTheme.colorFor(MzTableState.dirty),
          _tokens.colors.success.withValues(alpha: 0.16),
        );
        expect(theme.toggleTheme.iconColor, _tokens.colors.onSurface);
        expect(theme.toggleTheme.guideColor, _tokens.colors.outline);
        expect(theme.toggleTheme.guideHoverColor, _tokens.colors.primary);
        expect(theme.toggleTheme.guideActiveColor, _tokens.colors.primary);
        expect(theme.toggleTheme.guideStrokeWidth, 1);
        expect(theme.toggleTheme.guides, isNull);
        expect(theme.headerCellTheme.focusColor, _tokens.colors.focus);
        expect(
          theme.rowDecorationFor(WidgetState.hovered)?.color,
          _tokens.colors.hover,
        );
        expect(
          theme.rowDecorationFor(MzTableState.highlighted)?.color,
          _tokens.colors.focus,
        );
        expect(
          theme.rowDecorationFor(WidgetState.disabled)?.color,
          _tokens.colors.surfaceVariant,
        );
        expect(
          theme.cellTheme.highlightedColumnDecoration?.color,
          _tokens.colors.onSurface.withValues(alpha: 0.08),
        );
        expect(theme.pinTheme.shadow?.color, isNotNull);
      });

      test('is equal per tokens', () {
        expect(
          MzTableThemeData.fromTokens(_tokens),
          MzTableThemeData.fromTokens(_tokens),
        );
      });

      test(
        'dirty cell fill meets WCAG AA 4.5:1 contrast in Light and Dark',
        () {
          double contrastRatio(Color fg, Color bg) {
            final l1 = fg.computeLuminance();
            final l2 = bg.computeLuminance();
            return (math.max(l1, l2) + 0.05) / (math.min(l1, l2) + 0.05);
          }

          final cases = <String, MzTableTokens>{
            'neutral light': MzTableTokens.fallback,
            'neutral dark': MzTableTokens.fallbackDark,
            'material light': mzTableTokensFromMaterial(ThemeData.light()),
            'material dark': mzTableTokensFromMaterial(ThemeData.dark()),
          };
          for (final MapEntry(:key, value: tokens) in cases.entries) {
            final theme = MzTableThemeData.fromTokens(tokens);
            final dirty = theme.cellTheme.colorFor(MzTableState.dirty);
            expect(dirty, isNotNull, reason: key);
            expect(
              dirty!.a,
              lessThan(1.0),
              reason: '$key should be alpha-tinted',
            );
            final blended = Color.alphaBlend(dirty, tokens.colors.surface);
            expect(
              contrastRatio(tokens.colors.onSurface, blended),
              greaterThanOrEqualTo(4.5),
              reason: '$key dirty cell contrast against onSurface',
            );
          }
        },
      );

      test('density maps to table row heights', () {
        expect(
          MzTableThemeData.fromTokens(
            const MzTableTokens(density: MzTableDensity.compact),
          ).dataRowHeight,
          28,
        );
        expect(
          MzTableThemeData.fromTokens(MzTableTokens.fallback).dataRowHeight ??
              MzTableThemeData.defaultRowHeight,
          MzTableThemeData.defaultRowHeight,
        );
      });

      test('the neutral fallback carries no Material blue', () {
        final theme = MzTableThemeData.fromTokens(MzTableTokens.fallback);
        for (final color in [theme.cellTheme.fillHandleColor]) {
          expect(color, MzTableColors.neutral.primary);
          expect(color, isNot(const Color(0xff1976d2)));
          expect(color, isNot(const Color(0xff1a73e8)));
        }
      });
    });

    group('resolution', () {
      testWidgets('without any theme the neutral tokens apply', (tester) async {
        final data = await _resolve(
          tester,
          (child) =>
              Directionality(textDirection: TextDirection.ltr, child: child),
        );
        expect(data.cellTheme.fillHandleColor, MzTableColors.neutral.primary);
      });

      testWidgets('a nearer table theme goes over the tokens', (tester) async {
        const themed = Color(0xff123456);
        final data = await _resolve(
          tester,
          (child) => MzTableTheme(
            data: MzTableThemeData(tokens: _tokens),
            child: MzTableTheme.merge(
              data: const MzTableThemeData(
                cellTheme: MzTableCellThemeData(fillHandleColor: themed),
              ),
              child: child,
            ),
          ),
        );
        expect(data.cellTheme.fillHandleColor, themed);
        expect(data.cellTheme.errorColor, _danger);
      });
    });

    // The legacy theming case "widget style over MzTableTheme over tokens"
    // (test/legacy/theme/mz_table_theme_theming_test.dart): the fill handle
    // a range shows while the table fills (MzTableEditing.onFill) takes the
    // tokens' brand mark, then the table theme's colour, then the style's
    // (MzTableTheme.merge nearer the table).
    testWidgets('the fill handle on a range: widget style over MzTableTheme '
        'over tokens', (tester) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      controller.range.startRange(1, 'a');
      Widget host({MzTableThemeData? table, MzTableThemeData? style}) =>
          Directionality(
            textDirection: TextDirection.ltr,
            child: MzTableTheme(
              data: (table ?? const MzTableThemeData()).copyWith(
                tokens: _tokens,
              ),
              child: SizedBox(
                width: 300,
                height: 300,
                child: MzTableTheme.merge(
                  data: style ?? const MzTableThemeData(),
                  child: MzTable.builder(
                    rowCount: 3,
                    rowKey: (row) => row,
                    columns: [
                      for (final id in ['a', 'b'])
                        MzColumn(
                          id: id,
                          width: const MzColumnWidth.fixed(100),
                          text: (row) => '$id$row',
                        ),
                    ],
                    controller: controller,
                    // The fill handle comes with editing's onFill.
                    editing: MzTableEditing(onFill: (_) {}),
                    selection: const MzTableSelection.cells(),
                  ),
                ),
              ),
            ),
          );
      RenderObject handleRow() => tester.renderObject(dataRow(1));
      // The handle is a 7px square on the cell's bottom trailing corner.
      PaintPattern handle(Color color) {
        final height = tester.getSize(dataRow(1)).height;
        final rect = Rect.fromLTWH(100 - 7, height - 7, 7, 7);
        return paints..something(
          (method, args) =>
              method == #drawRect &&
              args[0] == rect &&
              // A Paint keeps its colour in 32 bits.
              (args[1] as Paint).color.toARGB32() == color.toARGB32(),
        );
      }

      await tester.pumpWidget(host());
      expect(handleRow(), handle(_brandMark));

      const themed = Color(0xff123456);
      await tester.pumpWidget(
        host(
          table: const MzTableThemeData(
            cellTheme: MzTableCellThemeData(fillHandleColor: themed),
          ),
        ),
      );
      expect(handleRow(), handle(themed));

      const styled = Color(0xff654321);
      await tester.pumpWidget(
        host(
          table: const MzTableThemeData(
            cellTheme: MzTableCellThemeData(fillHandleColor: themed),
          ),
          style: const MzTableThemeData(
            cellTheme: MzTableCellThemeData(fillHandleColor: styled),
          ),
        ),
      );
      expect(handleRow(), handle(styled));
    });

    group('lerp', () {
      test('interpolates colours and sizes, switches the rest', () {
        const a = MzTableThemeData(
          dataRowHeight: 20,
          cellTheme: MzTableCellThemeData(fillHandleColor: Color(0xff000000)),
          headerCellTheme: MzTableHeaderCellThemeData(
            sortIconSize: 10,
            sortIconPosition: MzSortIconPosition.start,
          ),
        );
        const b = MzTableThemeData(
          dataRowHeight: 40,
          cellTheme: MzTableCellThemeData(fillHandleColor: Color(0xffffffff)),
          headerCellTheme: MzTableHeaderCellThemeData(
            sortIconSize: 20,
            sortIconPosition: MzSortIconPosition.end,
          ),
        );
        final mid = a.lerp(b, 0.5);
        expect(
          mid.cellTheme.fillHandleColor,
          Color.lerp(const Color(0xff000000), const Color(0xffffffff), 0.5),
        );
        expect(mid.headerCellTheme.sortIconSize, 15);
        expect(mid.dataRowHeight, 30);
        expect(
          a.lerp(b, 0.4).headerCellTheme.sortIconPosition,
          MzSortIconPosition.start,
        );
        expect(
          a.lerp(b, 0.6).headerCellTheme.sortIconPosition,
          MzSortIconPosition.end,
        );
        expect(a.lerp(null, 0.5), same(a));
      });

      test('copyWith and merge carry the new fields', () {
        const base = MzTableThemeData(
          cellTheme: MzTableCellThemeData(fillHandleColor: Color(0xff000001)),
        );
        final copy = base.copyWith(
          headerCellTheme: base.headerCellTheme.copyWith(menuIconSize: 20),
        );
        expect(copy.headerCellTheme.menuIconSize, 20);
        expect(copy.cellTheme.fillHandleColor, base.cellTheme.fillHandleColor);
        expect(copy == base, isFalse);
        expect(base.copyWith(), base);
        final merged = base.merge(
          const MzTableThemeData(
            pinTheme: MzTablePinThemeData(
              shadow: MzPinShadow(color: Color(0xff000002)),
            ),
          ),
        );
        expect(merged.cellTheme.fillHandleColor, const Color(0xff000001));
        expect(merged.pinTheme.shadow?.color, const Color(0xff000002));
      });

      test('merge combines disjoint rowTextStyle and cellStyle cleanly', () {
        const base = MzTableThemeData(
          rowTextStyle: WidgetStatePropertyAll(TextStyle(fontSize: 16)),
          cellStyle: MzCellStyle(padding: EdgeInsets.all(8)),
        );
        const over = MzTableThemeData(
          rowTextStyle: WidgetStatePropertyAll(TextStyle(color: Colors.red)),
          cellStyle: MzCellStyle(alignment: Alignment.centerRight),
        );
        final merged = base.merge(over);
        final text = merged.rowTextStyle?.resolve(const {});
        expect(text?.fontSize, 16);
        expect(text?.color, Colors.red);
        expect(merged.cellStyle?.padding, const EdgeInsets.all(8));
        expect(merged.cellStyle?.alignment, Alignment.centerRight);
      });

      test(
        'lerp interpolates cellStyle on table, row, and header cell themes',
        () {
          const a = MzTableThemeData(
            cellStyle: MzCellStyle(padding: EdgeInsets.all(4)),
            headerTheme: MzTableRowThemeData(
              cellStyle: MzCellStyle(padding: EdgeInsets.all(4)),
            ),
            headerCellTheme: MzTableHeaderCellThemeData(
              style: MzCellStyle(padding: EdgeInsets.all(2)),
            ),
          );
          const b = MzTableThemeData(
            cellStyle: MzCellStyle(padding: EdgeInsets.all(12)),
            headerTheme: MzTableRowThemeData(
              cellStyle: MzCellStyle(padding: EdgeInsets.all(12)),
            ),
            headerCellTheme: MzTableHeaderCellThemeData(
              style: MzCellStyle(padding: EdgeInsets.all(10)),
            ),
          );
          final mid = a.lerp(b, 0.5);
          expect(mid.cellStyle?.padding, const EdgeInsets.all(8));
          expect(mid.headerTheme?.cellStyle?.padding, const EdgeInsets.all(8));
          expect(mid.headerCellTheme.style?.padding, const EdgeInsets.all(6));
        },
      );

      test('surface handles elevation: double.nan and positive elevation', () {
        expect(const MzTableThemeData(elevation: double.nan).surface, isNull);
        expect(
          const MzTableThemeData(elevation: double.infinity).surface,
          isNull,
        );
        final raised = const MzTableThemeData(elevation: 4).surface;
        expect(raised?.shadows, hasLength(1));
        expect(raised?.shadows?.single.blurRadius, 8);
        expect(
          const MzTableThemeData(
            headerTheme: MzTableRowThemeData(height: 36),
            dataRowHeight: 40,
          ).filterRowHeight,
          36,
        );
        expect(const MzTableThemeData(dataRowHeight: 40).groupPanelHeight, 40);
      });

      testWidgets(
        'mzTableThemeWithTextScale grows explicit row theme heights at 2x',
        (tester) async {
          const base = MzTableThemeData(
            dataRowHeight: 40,
            headerTheme: MzTableRowThemeData(height: 44),
            footerTheme: MzTableRowThemeData(height: 36),
            bandTheme: MzTableRowThemeData(height: 30),
            groupTheme: MzTableRowThemeData(height: 34),
            filterRowTheme: MzTableRowThemeData(height: 38),
            groupPanelTheme: MzTableRowThemeData(height: 32),
          );
          late MzTableThemeData scaled;
          await tester.pumpWidget(
            MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: Builder(
                builder: (context) {
                  scaled = mzTableThemeWithTextScale(base, context);
                  return const SizedBox();
                },
              ),
            ),
          );
          expect(scaled.rowHeight, greaterThan(40));
          expect(scaled.headerHeight, greaterThan(44));
          expect(scaled.footerTheme!.height, greaterThan(36));
          expect(scaled.bandTheme!.height, greaterThan(30));
          expect(scaled.groupTheme!.height, greaterThan(34));
          expect(scaled.filterRowTheme!.height, greaterThan(38));
          expect(scaled.groupPanelTheme!.height, greaterThan(32));
        },
      );

      test('focus ring falls back to onSurface on low-contrast tokens', () {
        final lowContrast = MzTableTokens.fallback.copyWith(
          colors: MzTableTokens.fallback.colors.copyWith(
            surface: const Color(0xFF808080),
            onSurface: const Color(0xFF888888),
            primary: const Color(0xFF848484),
          ),
        );
        final resolved = MzTableThemeData.fromTokens(lowContrast);
        expect(
          resolved.cellTheme.focusedBorder?.color,
          const Color(0xFF888888),
        );
      });

      test('MzTableCellThemeData saving fields: fromTokens, copyWith, merge, '
          'lerp, ==, hashCode, diagnostics, and asserts', () {
        void painterA(Canvas c, Rect r, double p, Color col, TextDirection d) {}
        void painterB(Canvas c, Rect r, double p, Color col, TextDirection d) {}

        final fromTokens = MzTableThemeData.fromTokens(MzTableTokens.fallback);
        expect(
          fromTokens.cellTheme.savingColor,
          MzTableTokens.fallback.colors.primary,
        );

        final a = MzTableCellThemeData(
          savingColor: const Color(0xFF112233),
          savingStyle: MzCellSavingStyle.line,
          savingAlignment: Alignment.topCenter,
          savingThickness: 2,
          savingSize: 10,
          savingPeriod: const Duration(milliseconds: 800),
          savingPainter: painterA,
        );
        final b = MzTableCellThemeData(
          savingColor: const Color(0xFF334455),
          savingStyle: MzCellSavingStyle.spinner,
          savingAlignment: Alignment.bottomCenter,
          savingThickness: 4,
          savingSize: 18,
          savingPeriod: const Duration(milliseconds: 1600),
          savingPainter: painterB,
        );

        expect(a.copyWith(), a);
        expect(a.copyWith().hashCode, a.hashCode);
        expect(a.copyWith(savingColor: const Color(0xFF999999)), isNot(a));
        expect(a.copyWith(savingStyle: MzCellSavingStyle.dot), isNot(a));
        expect(a.copyWith(savingAlignment: Alignment.center), isNot(a));
        expect(a.copyWith(savingThickness: 3), isNot(a));
        expect(a.copyWith(savingSize: 14), isNot(a));
        expect(
          a.copyWith(savingPeriod: const Duration(milliseconds: 500)),
          isNot(a),
        );
        expect(a.copyWith(savingPainter: painterB), isNot(a));

        final merged = a.merge(b);
        expect(merged.savingColor, b.savingColor);
        expect(merged.savingStyle, b.savingStyle);
        expect(merged.savingAlignment, b.savingAlignment);
        expect(merged.savingThickness, b.savingThickness);
        expect(merged.savingSize, b.savingSize);
        expect(merged.savingPeriod, b.savingPeriod);
        expect(merged.savingPainter, b.savingPainter);
        expect(a.merge(const MzTableCellThemeData()), a);

        final mid = MzTableCellThemeData.lerp(a, b, 0.5);
        expect(mid.savingColor, Color.lerp(a.savingColor, b.savingColor, .5));
        expect(mid.savingStyle, b.savingStyle);
        expect(mid.savingAlignment, Alignment.center);
        expect(mid.savingThickness, 3);
        expect(mid.savingSize, 14);
        expect(mid.savingPeriod, b.savingPeriod);
        expect(mid.savingPainter, b.savingPainter);

        final early = MzTableCellThemeData.lerp(a, b, 0.25);
        expect(early.savingStyle, a.savingStyle);
        expect(early.savingPeriod, a.savingPeriod);
        expect(early.savingPainter, a.savingPainter);

        final desc = a.toString();
        expect(desc, contains('savingColor'));
        expect(desc, contains('savingStyle'));
        expect(desc, contains('savingAlignment'));
        expect(desc, contains('savingThickness'));
        expect(desc, contains('savingSize'));
        expect(desc, contains('savingPeriod'));
        expect(desc, contains('has savingPainter'));

        expect(
          () => MzTableCellThemeData(savingThickness: 0),
          throwsAssertionError,
        );
        expect(
          () => MzTableCellThemeData(savingThickness: double.infinity),
          throwsAssertionError,
        );
        expect(
          () => MzTableCellThemeData(savingThickness: double.nan),
          throwsAssertionError,
        );
        expect(() => MzTableCellThemeData(savingSize: 0), throwsAssertionError);
        expect(
          () => MzTableCellThemeData(savingSize: double.infinity),
          throwsAssertionError,
        );
        expect(
          () => MzTableCellThemeData(savingSize: double.nan),
          throwsAssertionError,
        );
      });

      test('editableCellStyle & editableCellInset support copyWith, merge, '
          'lerp, equality, and diagnostics', () {
        final styleA = MzCellStyle.inputField(
          fillColor: const Color(0xFF111111),
          borderColor: const Color(0xFF222222),
        );
        final styleB = MzCellStyle.inputField(
          fillColor: const Color(0xFFEEEEEE),
          borderColor: const Color(0xFFDDDDDD),
        );
        final a = MzTableCellThemeData(
          editableCellStyle: styleA,
          editableCellInset: const EdgeInsets.all(2),
        );
        final b = MzTableCellThemeData(
          editableCellStyle: styleB,
          editableCellInset: const EdgeInsets.all(6),
        );
        expect(a.copyWith(), a);
        expect(a.copyWith().hashCode, a.hashCode);
        expect(a.copyWith(editableCellStyle: styleB), isNot(a));
        expect(
          a.copyWith(editableCellInset: const EdgeInsets.all(8)),
          isNot(a),
        );

        final merged = a.merge(b);
        expect(merged.editableCellInset, const EdgeInsets.all(6));
        expect(
          merged.editableCellStyle?.background?.resolve(MzTableStates.none),
          const Color(0xFFEEEEEE),
        );
        expect(a.merge(const MzTableCellThemeData()), a);

        final mid = MzTableCellThemeData.lerp(a, b, 0.5);
        expect(mid.editableCellInset, const EdgeInsets.all(4));
        expect(
          mid.editableCellStyle?.background?.resolve(MzTableStates.none),
          Color.lerp(const Color(0xFF111111), const Color(0xFFEEEEEE), 0.5),
        );

        final desc = a.toString();
        expect(desc, contains('editableCellStyle'));
        expect(desc, contains('editableCellInset'));
      });
    });
  });
}
