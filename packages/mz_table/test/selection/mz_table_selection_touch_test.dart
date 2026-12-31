// What a press does is done as a mouse button goes down, so that a drag selects
// a range. A finger or a stylus may be about to scroll: theirs is done as the
// tap is over, and a scroll does none of it, however long the finger rested.

import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';

import '../support/fuzz_seeds.dart';
import '../support/selection_bench.dart';

const Duration _rest = Duration(milliseconds: 250);

void main() {
  late SelectionBench b;

  String? cursor() => switch (b.controller.cursor.value) {
    MzCellPosition(:final column, :final rowKey) => '$column$rowKey',
    null => null,
  };

  double scrolled(WidgetTester tester) => tester
      .stateList<ScrollableState>(find.byType(Scrollable))
      .firstWhere((s) => s.position.axis == Axis.vertical)
      .position
      .pixels;

  // Puts a finger down at [from], waits, and scrolls the rows with it.
  Future<void> scroll(
    WidgetTester tester,
    Offset from, {
    Duration rest = _rest,
    PointerDeviceKind kind = PointerDeviceKind.touch,
    Offset step = const Offset(0, -8),
  }) async {
    final finger = await tester.startGesture(from, kind: kind);
    await tester.pump(rest);
    for (var i = 0; i < 15; i++) {
      await finger.moveBy(step);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await finger.up();
    await tester.pumpAndSettle();
  }

  SelectionBench bench(WidgetTester tester, {int rows = 60}) =>
      SelectionBench(tester, rows: [for (var i = 0; i < rows; i++) i]);

  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.stylus]) {
    for (final rest in [Duration.zero, _rest]) {
      testWidgets('a ${kind.name} that rests ${rest.inMilliseconds} ms and '
          'scrolls leaves the cursor, the range and the edit', (tester) async {
        final events = <MzCellEditEvent>[];
        b = bench(tester);
        await b.pump(editing: MzTableEditing(onEdit: events.add));
        await b.tap(1, 'a');
        await b.key(LogicalKeyboardKey.arrowDown, shift: true);
        await scroll(tester, b.at(9, 'b'), kind: kind, rest: rest);
        expect(scrolled(tester), greaterThan(0));
        expect(cursor(), 'a2');
        expect(b.range.ranges, [const MzCellRange(1, 'a', 2, 'a')]);

        await b.key(LogicalKeyboardKey.f2);
        await tester.enterText(find.byType(EditableText), 'half');
        events.clear();
        await scroll(
          tester,
          b.at(9, 'b'),
          kind: kind,
          rest: rest,
          step: const Offset(0, 8),
        );
        expect(events, isEmpty);
        expect(b.controller.cursor.value?.active, isTrue);
        expect(find.text('half'), findsOneWidget);
      });
    }

    testWidgets('a tap of a ${kind.name} acts as it ends, however long it is', (
      tester,
    ) async {
      b = bench(tester);
      await b.pump();
      await b.tap(1, 'a');
      final finger = await tester.startGesture(b.at(4, 'b'), kind: kind);
      await tester.pump(_rest);
      expect(cursor(), 'a1');
      await finger.up();
      await tester.pump();
      expect(cursor(), 'b4');
      expect(b.shown, {'b4'});
    });
  }

  testWidgets('a mouse button acts as it goes down', (tester) async {
    b = bench(tester);
    await b.pump();
    final mouse = await tester.startGesture(
      b.at(4, 'b'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(cursor(), 'b4');
    await mouse.moveTo(b.at(6, 'c'));
    await tester.pump();
    expect(b.shown, {'b4', 'c4', 'b5', 'c5', 'b6', 'c6'});
    await mouse.up();
  });

  testWidgets('a finger drags a range where nothing scrolls', (tester) async {
    b = bench(tester, rows: 6);
    await b.pump();
    final finger = await tester.startGesture(b.at(1, 'a'));
    await tester.pump(_rest);
    await finger.moveTo(b.at(3, 'b'));
    await tester.pump();
    await finger.up();
    await tester.pump();
    expect(b.shown, {'a1', 'b1', 'a2', 'b2', 'a3', 'b3'});
  });

  testWidgets('a finger scrolls from a group row, a checkbox and a control of '
      'the row without a press', (tester) async {
    b = SelectionBench(
      tester,
      rows: ['g', for (var i = 0; i < 60; i++) i],
    );
    await b.pump(
      selection: b.both,
      details: MzRowDetails(
        toggleColumn: 'a',
        onExpansionChanged: (_) => fail('a scroll opens nothing'),
        builder: (_, _) => const SizedBox(height: 40),
      ),
    );
    await b.tap(3, 'b');
    final checkbox =
        b.at(5, 'a') - Offset(b.controller.client!.cellRect(5, 'a')!.width, 0);
    for (final (from, step) in [
      (b.at(5, 'a'), const Offset(0, -8)),
      (checkbox, const Offset(0, 8)),
      (b.at(1, 'b') - const Offset(0, 40), const Offset(0, -8)),
    ]) {
      await scroll(tester, from, step: step);
      expect(cursor(), 'b2');
      expect(b.ticked, MzSelectedRows.none);
    }
  });

  testWidgets('a finger that scrolls from outside of the rows leaves the '
      'edit, a tap there ends it', (tester) async {
    final ends = <MzCellEditEnd>[];
    b = bench(tester);
    await b.pump(
      editing: MzTableEditing(
        onEdit: (event) {
          if (event is MzCellEditEnd) ends.add(event);
        },
      ),
    );
    await b.tap(1, 'a');
    await b.key(LogicalKeyboardKey.f2);
    await tester.enterText(find.byType(EditableText), 'half');
    await scroll(tester, b.headerOf('b'), step: const Offset(-8, 0));
    expect(ends, isEmpty);
    expect(b.controller.cursor.value?.active, isTrue);
    await tester.tapAt(b.headerOf('b'));
    await tester.pumpAndSettle();
    expect(ends.single.value, 'half');
  });

  testWidgets('a long press opens the menu of the cell under it', (
    tester,
  ) async {
    b = bench(tester);
    await b.pump(
      menu: (_, menu) => Text('menu ${menu.cell?.column}${menu.rowKey}'),
    );
    await b.tap(1, 'a');
    await tester.longPressAt(b.at(4, 'b'));
    await tester.pumpAndSettle();
    expect(find.text('menu b4'), findsOneWidget);
    expect(cursor(), 'b4');
    expect(b.shown, {'b4'});
  });

  testWidgets('a double tap of a finger edits', (tester) async {
    b = bench(tester);
    await b.pump(
      editing: const MzTableEditing(trigger: MzEditTrigger.doubleTap),
    );
    await tester.tapAt(b.at(2, 'b'));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(b.at(2, 'b'));
    await tester.pump();
    expect(cursor(), 'b2');
    expect(b.controller.cursor.value?.active, isTrue);
  });

  for (final seed in fuzzSeeds(25)) {
    testWidgets('seed $seed: only a tap and a mouse act', (tester) async {
      final random = Random(seed);
      T any<T>(List<T> of) => of[random.nextInt(of.length)];
      b = bench(tester);
      await b.pump(
        editing: const MzTableEditing(trigger: MzEditTrigger.manual),
      );
      await b.tap(1, 'a');
      var selected = {'a1'};
      final log = <String>[];
      for (var i = 0; i < 20; i++) {
        final kind = any(const [
          PointerDeviceKind.touch,
          PointerDeviceKind.stylus,
          PointerDeviceKind.unknown,
          PointerDeviceKind.mouse,
        ]);
        final top = (scrolled(tester) / 40).ceil();
        final row = top + 2 + random.nextInt(9);
        final column = any(b.ids);
        final rest = Duration(milliseconds: any([0, 50, 150, 300]));
        final drags = random.nextBool();
        log.add('${kind.name} $column$row ${rest.inMilliseconds} $drags');
        if (drags && kind != PointerDeviceKind.mouse) {
          await scroll(
            tester,
            b.at(row, column),
            rest: rest,
            kind: kind,
            step: Offset(0, any([-8, 8])),
          );
        } else {
          final pointer = await tester.startGesture(
            b.at(row, column),
            kind: kind,
          );
          await tester.pump(rest);
          selected = {'$column$row'};
          if (drags) {
            await pointer.moveTo(b.at(row + 1, column));
            await tester.pump();
            selected.add('$column${row + 1}');
          }
          await pointer.up();
          await tester.pump(const Duration(milliseconds: 400));
        }
        expect(b.cellsOf(b.range.ranges), selected, reason: log.join(', '));
        expect(selected, contains(cursor()), reason: log.join(', '));
      }
    });
  }
}
