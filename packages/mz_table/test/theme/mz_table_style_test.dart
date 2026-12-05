// Consolidated tests for theme/mz_table_style_test.dart.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/theme/mz_table_style.dart'
    show MzStateLayers, MzStateMerge, MzTextStyleMerge;

import '../support/table_harness.dart';

// ---- core (mz_table_style_test.dart) ----
// MzTableStyle: the row, column and cell looks of a table in one value,
// compared by its parts, so a table given an equal one builds no row again.

MzRowStyle? _row(int index) => null;
MzColumnStyle? _column(Object column) => null;
MzCellStyle? _cell(MzColumn column) => null;

// ---- state (mz_table_style_state_test.dart) ----
// MzTableState and MzTableStates: the table's own states resolve through
// Flutter's WidgetStateProperty beside WidgetState, in the order they
// turned on.

void main() {
  group('core', () {
    test('equal parts make equal styles', () {
      const a = MzTableStyle(row: _row, cell: _cell);
      const b = MzTableStyle(row: _row, cell: _cell);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(const MzTableStyle(row: _row)));
      expect(
        const MzTableStyle(column: _column),
        const MzTableStyle(column: _column),
      );
      expect(a, isNot(const MzTableStyle(row: _row, column: _column)));
      expect(const MzTableStyle(), isNot(a));
    });

    group('painter', () {
      Future<RenderMzTableRow> pump(
        WidgetTester tester,
        MzCellPainter p,
      ) async {
        await pumpApp(
          tester,
          MzTable.builder(
            rowCount: 3,
            columns: testColumns(more: 1),
            style: MzTableStyle(painter: p),
          ),
        );
        return rowsOf(tester, role: MzTableRowRole.data).first;
      }

      testWidgets('paints each data cell with its row, column and context', (
        tester,
      ) async {
        final seen = <(int, Object)>{};
        late MzCellPaintDetails last;
        await pump(tester, (canvas, rect, details) {
          seen.add((details.row, details.column.id));
          last = details;
          return false;
        });
        expect(seen, containsAll(<(int, Object)>[(0, 'name'), (2, 'c0')]));
        expect(last.textDirection, TextDirection.ltr);
        expect(last.textScaler.scale(10), 10);
        expect(last.textStyle.fontSize, isNotNull);
      });

      testWidgets('true paints in place of the text, false under it', (
        tester,
      ) async {
        final kept = await pump(tester, (canvas, rect, details) => false);
        expect(kept, paintsExactlyCountTimes(#drawParagraph, 3));
        final painted = await pump(tester, (canvas, rect, details) {
          canvas.drawRect(rect, Paint());
          return details.column.id != 'name';
        });
        expect(painted, paintsExactlyCountTimes(#drawParagraph, 1));
        expect(painted, paints..rect());
      });

      test('is part of the equality', () {
        bool p(Canvas canvas, Rect rect, MzCellPaintDetails d) => true;
        expect(MzTableStyle(painter: p), MzTableStyle(painter: p));
        expect(MzTableStyle(painter: p), isNot(const MzTableStyle()));
      });
    });
  });
  group('state', () {
    test('a set of states holds its widget states and its table states', () {
      final states = MzTableStates([
        MzTableState.highlighted,
        WidgetState.selected,
        MzTableState.editing,
        WidgetState.focused,
      ]);
      expect(states, {WidgetState.selected, WidgetState.focused});
      expect(states.toList(), [WidgetState.selected, WidgetState.focused]);
      expect(states.tableStates.toList(), [
        MzTableState.highlighted,
        MzTableState.editing,
      ]);
      expect(() => states.add(WidgetState.hovered), throwsUnsupportedError);
    });

    test('has answers for single states and their combinations', () {
      final states = MzTableStates([WidgetState.selected, MzTableState.dirty]);
      expect(states.has(WidgetState.selected), isTrue);
      expect(states.has(MzTableState.dirty), isTrue);
      expect(states.has(WidgetState.hovered), isFalse);
      expect(states.has(MzTableState.editing), isFalse);
      expect(states.has(WidgetState.selected & MzTableState.dirty), isTrue);
      expect(states.has(WidgetState.hovered | MzTableState.dirty), isTrue);
      expect(states.has(~MzTableState.editing), isTrue);
      expect(states.has(WidgetState.selected & MzTableState.editing), isFalse);
      // Operators invoked with MzTableState on the left and chained.
      final both = MzTableState.dirty & WidgetState.selected;
      final either = MzTableState.editing | MzTableState.dirty;
      final neither = ~(MzTableState.editing | WidgetState.hovered);
      final chained = (MzTableState.dirty & WidgetState.hovered) | either;
      expect(states.has(both), isTrue);
      expect(states.has(either), isTrue);
      expect(states.has(neither), isTrue);
      expect(states.has(chained), isTrue);
      expect(states.has(~MzTableState.dirty), isFalse);
      expect(both, MzTableState.dirty & WidgetState.selected);
      expect(
        both.hashCode,
        (MzTableState.dirty & WidgetState.selected).hashCode,
      );
      expect(both.toString(), '(MzTableState.dirty & WidgetState.selected)');
      expect(either.toString(), '(MzTableState.editing | MzTableState.dirty)');
      expect((~MzTableState.editing).toString(), '~MzTableState.editing');
    });

    test('a plain set of widget states has no table state', () {
      for (final state in MzTableState.values) {
        expect(state.isSatisfiedBy(WidgetState.values.toSet()), isFalse);
      }
      expect(MzTableStates.none, isEmpty);
      expect(MzTableStates.none.tableStates, isEmpty);
    });

    test('a WidgetStateProperty resolves table states as map keys', () {
      final look = WidgetStateProperty<int?>.fromMap({
        WidgetState.selected & MzTableState.editing: 1,
        MzTableState.highlighted: 2,
        WidgetState.selected: 3,
        WidgetState.any: 4,
      });
      expect(
        look.resolve(
          MzTableStates([WidgetState.selected, MzTableState.editing]),
        ),
        1,
      );
      expect(look.resolve(MzTableStates([MzTableState.highlighted])), 2);
      expect(look.resolve(MzTableStates([WidgetState.selected])), 3);
      expect(look.resolve(MzTableStates.none), 4);
      // A table state is not satisfied by Flutter's own state sets.
      expect(look.resolve({WidgetState.selected}), 3);
    });

    test('of gives one set per state, made once', () {
      for (final state in <WidgetStatesConstraint>[
        ...WidgetState.values,
        ...MzTableState.values,
      ]) {
        final alone = MzTableStates.of(state);
        expect([...alone, ...alone.tableStates], [state]);
        expect(MzTableStates.of(state), same(alone));
      }
      expect(
        () => MzTableStates.of(WidgetState.selected & WidgetState.hovered),
        throwsArgumentError,
      );
    });

    test('a merge of two state properties takes the upper value first', () {
      const base = WidgetStateProperty<int?>.fromMap({
        WidgetState.selected: 1,
        MzTableState.dirty: 2,
      });
      const over = WidgetStateProperty<int?>.fromMap({MzTableState.dirty: 3});
      final merged = MzStateMerge.of(base, over)!;
      expect(merged.resolve(MzTableStates.of(WidgetState.selected)), 1);
      expect(merged.resolve(MzTableStates.of(MzTableState.dirty)), 3);
      expect(merged.resolve(MzTableStates.none), isNull);
      expect(merged, MzStateMerge.of(base, over));
      expect(MzStateMerge.of(base, null), same(base));
      expect(MzStateMerge.of<int>(null, over), same(over));
    });

    test('the theme resolves its row and cell looks by table state', () {
      const highlighted = MzRowDecoration(color: Color(0xff112233));
      const editing = MzRowDecoration(color: Color(0xff445566));
      const dirty = Color(0xff778899);
      const theme = MzTableThemeData(
        rowDecoration: WidgetStateProperty.fromMap({
          MzTableState.highlighted: highlighted,
          MzTableState.editing: editing,
        }),
        cellTheme: MzTableCellThemeData(
          color: WidgetStateProperty.fromMap({MzTableState.dirty: dirty}),
        ),
      );
      expect(theme.rowDecorationFor(MzTableState.highlighted), highlighted);
      expect(theme.rowDecorationFor(MzTableState.editing), editing);
      expect(theme.rowDecorationFor(WidgetState.selected), isNull);
      expect(theme.cellTheme.colorFor(MzTableState.dirty), dirty);
      expect(theme.cellTheme.colorFor(WidgetState.selected), isNull);
      // A merged theme keeps the looks of the states the upper one leaves.
      final merged = theme.merge(
        const MzTableThemeData(
          rowDecoration: WidgetStateProperty.fromMap({
            MzTableState.editing: highlighted,
          }),
        ),
      );
      expect(merged.rowDecorationFor(MzTableState.highlighted), highlighted);
      expect(merged.rowDecorationFor(MzTableState.editing), highlighted);
      expect(merged.cellTheme.colorFor(MzTableState.dirty), dirty);
    });

    test(
      'a row decoration with no state is the base, its states the layers',
      () {
        const base = MzRowDecoration(color: Color(0xff101010));
        const selected = MzRowDecoration(color: Color(0xff202020));
        const theme = MzTableThemeData(
          rowDecoration: WidgetStateProperty.fromMap({
            WidgetState.selected: selected,
            MzTableState.highlighted: base,
            WidgetState.any: base,
          }),
        );
        expect(theme.rowBase, base);
        expect(theme.rowDecorationFor(WidgetState.selected), selected);
        // A state that resolves to the base paints no layer over it.
        expect(theme.rowDecorationFor(WidgetState.hovered), isNull);
        expect(theme.rowDecorationFor(MzTableState.highlighted), isNull);
        final layers = theme.rowLayers!;
        expect(layers.resolve(MzTableStates.none), isNull);
        expect(layers, MzStateLayers(theme.rowDecoration!));
        expect(MzStateLayers.of<int>(null), isNull);
        // Without a no-state value every state is a layer.
        const states = MzTableThemeData(
          rowDecoration: WidgetStateProperty.fromMap({
            MzTableState.highlighted: base,
          }),
        );
        expect(states.rowBase, isNull);
        expect(states.rowDecorationFor(MzTableState.highlighted), base);
      },
    );

    test('MzTableState combinators and state property hashCodes work', () {
      final both = MzTableState.rowHovered & MzTableState.highlighted;
      final either = MzTableState.rowHovered | MzTableState.editing;
      final negated = ~MzTableState.dirty;
      expect(
        both.isSatisfiedBy(
          MzTableStates({MzTableState.rowHovered, MzTableState.highlighted}),
        ),
        isTrue,
      );
      expect(
        both.isSatisfiedBy(MzTableStates({MzTableState.rowHovered})),
        isFalse,
      );
      expect(
        either.isSatisfiedBy(MzTableStates({MzTableState.editing})),
        isTrue,
      );
      expect(
        negated.isSatisfiedBy(MzTableStates({MzTableState.dirty})),
        isFalse,
      );
      expect(negated.isSatisfiedBy(MzTableStates.none), isTrue);
      // Chained combinators exercise _MzStateOp's &, |, ~ operators too.
      final chained = (both | MzTableState.dirty) & ~MzTableState.editing;
      final inverted = ~either;
      final notBoth = ~(MzTableState.editing & WidgetState.hovered);
      final orChain =
          (MzTableState.editing & WidgetState.hovered) | MzTableState.dirty;
      expect(
        chained.isSatisfiedBy(MzTableStates({MzTableState.dirty})),
        isTrue,
      );
      expect(
        chained.isSatisfiedBy(
          MzTableStates({MzTableState.dirty, MzTableState.editing}),
        ),
        isFalse,
      );
      expect(inverted.isSatisfiedBy(MzTableStates.none), isTrue);
      expect(
        inverted.isSatisfiedBy(MzTableStates({MzTableState.editing})),
        isFalse,
      );
      expect(
        notBoth.isSatisfiedBy(
          MzTableStates({MzTableState.editing, WidgetState.hovered}),
        ),
        isFalse,
      );
      expect(
        notBoth.isSatisfiedBy(MzTableStates({MzTableState.editing})),
        isTrue,
      );
      expect(
        orChain.isSatisfiedBy(MzTableStates({MzTableState.dirty})),
        isTrue,
      );
      expect(
        orChain.isSatisfiedBy(
          MzTableStates({MzTableState.editing, WidgetState.hovered}),
        ),
        isTrue,
      );
      expect(
        orChain.isSatisfiedBy(MzTableStates({MzTableState.editing})),
        isFalse,
      );
      // Flutter 3.41 dispatches `&`/`|`/`~` on static `WidgetStatesConstraint`
      // via an extension; dynamic dispatch also exercises `_MzStateOp`'s
      // instance operators directly (which Flutter 3.47 invokes statically).
      final dynamic op = both;
      // ignore: avoid_dynamic_calls, tests _MzStateOp instance operators on 3.41.
      final dynAnd = (op & MzTableState.dirty) as WidgetStatesConstraint;
      // ignore: avoid_dynamic_calls, tests _MzStateOp instance operators on 3.41.
      final dynOr = (op | MzTableState.dirty) as WidgetStatesConstraint;
      // ignore: avoid_dynamic_calls, tests _MzStateOp instance operators on 3.41.
      final dynNot = (~op) as WidgetStatesConstraint;
      expect(
        dynAnd.isSatisfiedBy(
          MzTableStates({
            MzTableState.rowHovered,
            MzTableState.highlighted,
            MzTableState.dirty,
          }),
        ),
        isTrue,
      );
      expect(
        dynAnd.isSatisfiedBy(MzTableStates({MzTableState.dirty})),
        isFalse,
      );
      expect(dynOr.isSatisfiedBy(MzTableStates({MzTableState.dirty})), isTrue);
      expect(dynNot.isSatisfiedBy(MzTableStates.none), isTrue);
      expect(
        dynNot.isSatisfiedBy(
          MzTableStates({MzTableState.rowHovered, MzTableState.highlighted}),
        ),
        isFalse,
      );

      const prop = WidgetStatePropertyAll<Color?>(Colors.red);
      const layers1 = MzStateLayers(prop);
      const layers2 = MzStateLayers(prop);
      expect(layers1.hashCode, layers2.hashCode);

      const merge1 = MzStateMerge(prop, prop);
      const merge2 = MzStateMerge(prop, prop);
      expect(merge1.hashCode, merge2.hashCode);

      const ts = WidgetStatePropertyAll<TextStyle?>(TextStyle(fontSize: 12));
      final tm1 = MzTextStyleMerge.of(ts, ts)!;
      final tm2 = MzTextStyleMerge.of(ts, ts)!;
      expect(tm1, tm2);
      expect(tm1.hashCode, tm2.hashCode);

      MzRowStyle? rowFn(int _) => null;
      final s1 = MzTableStyle(row: rowFn);
      final s2 = MzTableStyle(row: rowFn);
      expect(s1, s2);
      expect(s1.hashCode, s2.hashCode);
      expect(s1.toDiagnosticsNode().toStringDeep(), contains('has row'));
    });
  });
}
