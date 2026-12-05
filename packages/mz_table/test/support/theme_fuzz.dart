import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

// The seeded theme checks of test/theme/mz_table_theme_fuzz_test.dart,
// shared with the packages whose themes build on the table's (mz_timeline).

/// A random opaque color.
Color fuzzColor(Random r) => Color(0xff000000 | r.nextInt(0x1000000));

/// Quarters: exact under a lerp at 0.5.
double fuzzDouble(Random r) => (r.nextInt(80) + 1) / 4;

/// A random text style.
TextStyle fuzzTextStyle(Random r) => TextStyle(
  fontSize: fuzzDouble(r),
  color: fuzzColor(r),
  fontWeight: FontWeight.values[r.nextInt(FontWeight.values.length)],
);

/// Checks the theme class [name] over [seeds] seeds: [gen] makes a random
/// one (every field set when `full`), [fields] reads each field.
void checkThemeFuzz<C extends Object>(
  String name, {
  required C Function(Random r, {bool full}) gen,
  required List<(Symbol, Object? Function(C))> fields,
  required Function make,
  required List<int> seeds,
  C? Function(C? a, C? b, double t)? lerp,
  bool nullableLerp = true,
  bool copyWith = true,
  bool diagnostics = true,
  Set<Symbol> nullable = const {},
  Object? Function(Object? a, Object? b)? merge,
}) {
  C build(C a, Map<Symbol, Object?> changes) => Function.apply(make, const [], {
    for (final (field, read) in fields) field: read(a),
    ...changes,
  }) as C;
  for (final seed in seeds) {
    final r = Random(seed);
    final a = gen(r);
    final b = gen(r);
    final reason = '$name seed $seed';
    final copy = build(a, const {});
    expect(copy, a, reason: '$reason: ==');
    expect(copy.hashCode, a.hashCode, reason: '$reason: hashCode');
    expect(a == b, b == a, reason: '$reason: == symmetric');
    if (lerp != null) {
      expect(lerp(a, b, 0), a, reason: '$reason: lerp at 0');
      expect(lerp(a, b, 1), b, reason: '$reason: lerp at 1');
      expect(lerp(a, copy, 0.5), a, reason: '$reason: lerp of equals');
      if (nullableLerp) {
        expect(lerp(a, null, 0), a, reason: '$reason: lerp to null at 0');
        expect(lerp(null, b, 1), b, reason: '$reason: lerp from null at 1');
      }
    }
    final full = gen(r, full: true);
    final sparse = gen(r);
    if (merge != null) {
      expect(merge(a, null), a, reason: '$reason: merge null');
    }
    for (final (field, read) in fields) {
      // Sometimes null, where the field takes it.
      final other = nullable.contains(field) && r.nextInt(4) == 0
          ? read(sparse)
          : read(full);
      if (merge != null &&
          nullable.containsAll([
            for (final (f, _) in fields)
              if (f != field) f,
          ])) {
        final only = Function.apply(make, const [], {field: other}) as C;
        final merged = merge(a, only)! as C;
        for (final (kept, readKept) in fields) {
          if (kept == field) continue;
          expect(
            readKept(merged),
            readKept(a),
            reason: '$reason: merge of $field keeps $kept',
          );
        }
        final mine = read(a);
        final want = other == null
            ? mine
            : (mine is TextStyle
                  ? mine.merge(other as TextStyle)
                  : mine is MzCheckboxStyle
                  ? (other as MzCheckboxStyle).resolveFrom(mine)
                  : (mine != null && _merges(mine)
                        ? (mine as dynamic).merge(other)
                        : other));
        if (mine is WidgetStateProperty && other is WidgetStateProperty) {
          // A state property merges state by state: [other]'s, else mine.
          // Text styles merge, as Flutter's do.
          final got = read(merged)! as WidgetStateProperty<Object?>;
          for (final state in WidgetState.values) {
            final states = {state};
            final (over, under) = (other.resolve(states), mine.resolve(states));
            expect(
              got.resolve(states),
              over is TextStyle && under is TextStyle
                  ? under.merge(over)
                  : over ?? under,
              reason: '$reason: merge of $field in $state',
            );
          }
        } else {
          expect(read(merged), want, reason: '$reason: merge of $field');
        }
      }
      final changed = build(a, {field: other});
      final label = '$reason: $field';
      expect(read(changed), other, reason: label);
      if (other != read(a)) {
        expect(changed == a, isFalse, reason: '$label: == reads it');
      }
      // copyWith keeps a field given null, as Flutter's do.
      if (copyWith && other != null) {
        final copied = Function.apply(
          (a as dynamic).copyWith as Function,
          const [],
          {field: other},
        ) as C;
        expect(copied, changed, reason: '$label: copyWith');
      }
      if (lerp != null) {
        final mid = lerp(a, changed, 0.5)!;
        for (final (kept, readKept) in fields) {
          if (kept == field) continue;
          expect(
            readKept(mid),
            readKept(a),
            reason: '$label: lerp keeps $kept',
          );
        }
      }
    }
    if (diagnostics && full is Diagnosticable) {
      final names = {
        for (final p
            in (full as Diagnosticable).toDiagnosticsNode().getProperties())
          p.name,
      };
      expect(
        names,
        containsAll([for (final (field, _) in fields) symbolName(field)]),
        reason: '$reason: debugFillProperties',
      );
    }
  }
}

/// Whether [value] is a theme class whose merge goes field by field.
bool _merges(Object value) =>
    value is MzTableRowThemeData ||
    value is MzCellEditorThemeData ||
    value is MzCellEditorStyle ||
    value is MzHeaderLabelStyle ||
    value is MzCellStyle ||
    value is MzSwipeActionThemeData ||
    value is MzTableCellThemeData ||
    value is MzTableHeaderCellThemeData ||
    value is MzTableToggleThemeData ||
    value is MzTablePinThemeData;

/// The name of [symbol], as a diagnostics property names it.
String symbolName(Symbol symbol) {
  final text = '$symbol';
  return text.substring('Symbol("'.length, text.length - 2);
}
