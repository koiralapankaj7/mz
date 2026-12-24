// Alt+Left and Alt+Right in a table without navigation: they resize the
// column whose header was pressed last, wherever it is now, or the first that
// can be resized while that one cannot; and the table is a Tab stop, with an
// outline, only while there is one.

import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';

import '../support/fuzz_seeds.dart';
import '../support/keys_table.dart' show chord;
import '../support/table_harness.dart';

/// A table that only resizes columns, and what it reports.
class _Table {
  _Table(this.tester);

  final WidgetTester tester;
  final focus = FocusNode();
  final events = <MzColumnResizeEvent>[];

  /// The columns in order; those of [fixed] cannot be resized.
  Future<void> pump(List<String> ids, {Set<String> fixed = const {}}) =>
      pumpTable(
        tester,
        MzTable.builder(
          focusNode: focus,
          rowCount: 5,
          columns: [
            for (final id in ids)
              MzColumn(
                id: id,
                title: id,
                width: fixed.contains(id)
                    ? const MzColumnWidth.fixed(60)
                    : const MzColumnWidth.resizable(60),
                text: (row) => '$id$row',
              ),
          ],
          columnResizing: MzColumnResizing(onResize: events.add),
        ),
      );

  Future<void> pressHeader(String id) async {
    final rect = cellRect(tester, headerRow(), id)!;
    await tester.tapAt(rect.center);
    await tester.pump(kDoubleTapTimeout);
  }

  /// The column Alt+Right resizes, or null.
  Future<Object?> widened() async {
    events.clear();
    await chord(
      tester,
      LogicalKeyboardKey.altLeft,
      LogicalKeyboardKey.arrowRight,
    );
    return events.whereType<MzColumnResizeEnd>().singleOrNull?.columnId;
  }
}

/// Whether the table's outline shows.
bool _outlined(WidgetTester tester) => tester
    .widgetList<DecoratedBox>(find.byType(DecoratedBox))
    .any(
      (box) =>
          box.position == DecorationPosition.foreground &&
          switch (box.decoration) {
            BoxDecoration(border: _?) => true,
            _ => false,
          },
    );

void main() {
  testWidgets('the pressed column is resized after the columns moved', (
    tester,
  ) async {
    final t = _Table(tester);
    addTearDown(t.focus.dispose);
    await t.pump(['a', 'b', 'c']);
    await t.pressHeader('b');
    expect(await t.widened(), 'b');
    await t.pump(['b', 'a', 'c']);
    expect(await t.widened(), 'b');
    await t.pump(['a', 'c']);
    expect(await t.widened(), 'a', reason: 'b is gone: the first');
    await t.pump(['b', 'c', 'a'], fixed: {'b'});
    expect(await t.widened(), 'c', reason: 'b resizes no more: the first');
    await t.pump(['c', 'b', 'a']);
    expect(await t.widened(), 'b', reason: 'b resizes again');
  });

  for (final seed in fuzzSeeds(20)) {
    testWidgets('random presses and columns against a plain rule, seed $seed', (
      tester,
    ) async {
      final random = Random(seed);
      final t = _Table(tester);
      addTearDown(t.focus.dispose);
      const all = ['a', 'b', 'c', 'd', 'e', 'f'];
      var shown = all;
      var fixed = <String>{};
      String? pressed;
      await t.pump(shown);
      for (var step = 0; step < 15; step++) {
        switch (random.nextInt(3)) {
          case 0:
            pressed = shown[random.nextInt(shown.length)];
            await t.pressHeader(pressed);
          case 1:
            shown = ([...all]..shuffle(random)).sublist(random.nextInt(5));
            fixed = {
              for (final id in all)
                if (random.nextInt(4) == 0) id,
            };
            await t.pump(shown, fixed: fixed);
          default:
        }
        final free = shown.where((id) => !fixed.contains(id));
        // Without a column to resize the table gives the focus up.
        if (free.isNotEmpty && !t.focus.hasFocus) {
          t.focus.requestFocus();
          await tester.pump();
        }
        expect(
          await t.widened(),
          free.contains(pressed) ? pressed : free.firstOrNull,
          reason: 'step $step: $shown, fixed $fixed, pressed $pressed',
        );
      }
    });
  }

  testWidgets('Tab stops, with an outline, only at a table with a column to '
      'resize', (tester) async {
    final t = _Table(tester);
    addTearDown(t.focus.dispose);
    await t.pump(['a', 'b'], fixed: {'a', 'b'});
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(t.focus.hasFocus, isFalse);

    await t.pump(['a', 'b'], fixed: {'a'});
    expect(_outlined(tester), isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(t.focus.hasFocus, isTrue);
    expect(_outlined(tester), isTrue);
    expect(await t.widened(), 'b');
  });
}
