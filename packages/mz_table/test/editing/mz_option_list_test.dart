// A long choice list: every option has the height its label needs, whatever
// the text scale; the list opens with the current option in view, is full of
// options wherever it is scrolled, and builds the options in view only.

import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/editing/mz_option_list.dart';

import '../support/edit_harness.dart' show onCommit;
import '../support/fuzz_seeds.dart';
import '../support/table_harness.dart';

/// The options the table built since a list opened.
final _built = <int>{};

/// Shows a table whose cell has the options [labels], the option [current] as
/// its value; adds the options picked to [picked].
Future<void> _show(
  WidgetTester tester,
  List<String> labels, {
  required int current,
  required bool material,
  double textScale = 1,
  Size size = const Size(800, 600),
  MzTableController? controller,
  List<Object?>? picked,
}) {
  final table = MzTable.builder(
    controller: controller,
    rowCount: 2,
    rowKey: (row) => row,
    itemExtent: 40,
    columns: [
      MzColumn(
        id: 'a',
        width: const MzColumnWidth.fixed(200),
        type: MzColumnType.choice<int>(
          value: (row) => current,
          options: [for (var i = 0; i < labels.length; i++) i],
          labelOf: (i) {
            _built.add(i);
            return labels.elementAtOrNull(i) ?? 'gone';
          },
          editable: true,
        ),
      ),
    ],
    editing: MzTableEditing(onEdit: onCommit((end) => picked?.add(end.value))),
  );
  return pumpTable(
    tester,
    MediaQuery(
      data: MediaQueryData(
        size: size,
        textScaler: TextScaler.linear(textScale),
      ),
      child: material ? MzMaterialTableTheme(child: table) : table,
    ),
    size: size,
  );
}

/// Opens the choice list of the cell; returns the options picked from then on.
Future<List<Object?>> _open(
  WidgetTester tester,
  List<String> labels, {
  required int current,
  required bool material,
  double textScale = 1,
  Size size = const Size(800, 600),
}) async {
  final controller = MzTableController();
  addTearDown(controller.dispose);
  final picked = <Object?>[];
  await _show(
    tester,
    labels,
    current: current,
    material: material,
    textScale: textScale,
    size: size,
    controller: controller,
    picked: picked,
  );
  controller.cursor.value = const MzCellPosition(
    row: 0,
    rowKey: 0,
    column: 'a',
    active: true,
  );
  _built.clear();
  await tester.pumpAndSettle();
  return picked;
}

/// The view of the open list.
Rect _view(WidgetTester tester) => tester.getRect(find.byType(MzOptionList));

/// The option called [label] in the open list.
Finder _option(String label) =>
    find.descendant(of: find.byType(MzOptionList), matching: find.text(label));

/// The option that has the focus.
String _focused(WidgetTester tester) => tester
    .widget<Text>(
      find.descendant(
        of: find.byElementPredicate((e) => e == primaryFocus!.context),
        matching: find.byType(Text),
      ),
    )
    .data!;

/// Expects every shown option whole: as high as its text needs, one below the
/// other in the order of [labels].
void _expectWhole(WidgetTester tester, List<String> labels, String reason) {
  final view = _view(tester);
  Rect? above;
  for (final label in labels) {
    final text = _option(label);
    if (text.evaluate().isEmpty) continue;
    final rect = tester.getRect(text);
    if (!rect.overlaps(view)) continue;
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: text, matching: find.byType(RichText)),
    );
    expect(
      rect.height,
      greaterThanOrEqualTo(
        paragraph.getMaxIntrinsicHeight(paragraph.constraints.maxWidth) - 0.5,
      ),
      reason: '$reason: "$label" is cut',
    );
    if (above != null) {
      expect(
        rect.top,
        greaterThan(above.bottom - 0.01),
        reason: '$reason: "$label" is not below the option before it',
      );
    }
    above = rect;
  }
  expect(above, isNotNull, reason: reason);
}

/// Expects the options to fill the view of the open list.
void _expectFull(WidgetTester tester, String reason) {
  final view = _view(tester);
  final shown = [
    for (final text
        in find
            .descendant(
              of: find.byType(MzOptionList),
              matching: find.byType(Text),
            )
            .evaluate())
      if (tester.getRect(find.byWidget(text.widget)) case final rect
          when rect.overlaps(view))
        rect,
  ];
  expect(
    shown.map((r) => r.top).reduce(min),
    lessThan(view.top + 40),
    reason: reason,
  );
  expect(
    shown.map((r) => r.bottom).reduce(max),
    greaterThan(view.bottom - 40),
    reason: reason,
  );
}

List<String> _options(int count) => [
  for (var i = 0; i < count; i++) 'Option $i',
];

void main() {
  for (final material in [false, true]) {
    final look = material ? 'material' : 'plain';

    testWidgets('$look: options are as high as in a short list at text scale '
        '3', (tester) async {
      double step() =>
          tester.getTopLeft(find.text('o2')).dy -
          tester.getTopLeft(find.text('o1')).dy;
      List<String> options(int count) => [
        for (var i = 0; i < count; i++) 'o$i',
      ];
      await _open(
        tester,
        options(MzOptionList.few),
        current: 0,
        material: material,
        textScale: 3,
      );
      expect(find.byType(MzOptionList), findsNothing);
      final short = step();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await _open(
        tester,
        options(MzOptionList.few + 1),
        current: 0,
        material: material,
        textScale: 3,
      );
      expect(find.byType(MzOptionList), findsOneWidget);
      expect(step(), moreOrLessEquals(short));
    });

    testWidgets('$look: builds the options in view only, wherever it opens', (
      tester,
    ) async {
      final labels = _options(100000);
      for (final current in [0, 50000, 99999]) {
        await _open(tester, labels, current: current, material: material);
        expect(_built.length, lessThan(60), reason: 'opens at $current');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }
    });

    testWidgets('$look: tells a screen reader its count and the options in '
        'view', (tester) async {
      final handle = tester.ensureSemantics();
      final labels = _options(200);
      for (final current in [0, 60, 100, 199]) {
        await _open(tester, labels, current: current, material: material);
        for (final by in [0.0, -500.0, 900.0]) {
          if (by != 0) {
            await tester.drag(find.byType(MzOptionList), Offset(0, by));
            await tester.pumpAndSettle();
          }
          final view = _view(tester);
          final shown = labels.indexWhere(
            (label) =>
                _option(label).evaluate().isNotEmpty &&
                tester.getRect(_option(label)).overlaps(view),
          );
          var node = tester.getSemantics(_option(labels[shown]));
          while (node.getSemanticsData().scrollPosition == null) {
            node = node.parent!;
          }
          final data = node.getSemanticsData();
          expect(data.scrollChildCount, 200);
          // The option before may show its bottom edge, without its label.
          expect(
            data.scrollIndex,
            inInclusiveRange(shown - 1, shown),
            reason: 'at $current, by $by',
          );
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }
      handle.dispose();
    });

    testWidgets('$look: options may go while it is open', (tester) async {
      for (final current in [59, 40, 0]) {
        await _open(tester, _options(60), current: current, material: material);
        _expectWhole(tester, _options(60), '$current of 60');
        await _show(
          tester,
          _options(30),
          current: min(current, 29),
          material: material,
          controller: tester.widget<MzTable>(find.byType(MzTable)).controller,
        );
        await tester.pumpAndSettle();
        _expectWhole(tester, _options(30), '$current of 60, then of 30');
        _expectFull(tester, '$current of 60, then of 30');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }
    });

    for (final (count, current) in [
      (25, 0),
      (25, 12),
      (25, 20),
      (25, 24),
      (30, 26),
      (100, 60),
      (100, 98),
      (100, 99),
    ]) {
      for (final height in [600.0, 200.0]) {
        testWidgets('$look: opens at option $current of $count in a window '
            '$height high, and is full at both ends', (tester) async {
          await _open(
            tester,
            _options(count),
            current: current,
            material: material,
            size: Size(800, height),
          );
          final view = _view(tester);
          final option = tester.getRect(_option('Option $current'));
          expect(option.top, greaterThanOrEqualTo(view.top));
          expect(option.bottom, lessThanOrEqualTo(view.bottom));
          _expectFull(tester, 'as it opens');
          for (final (end, by) in [(count - 1, -400.0), (0, 400.0)]) {
            final label = 'Option $end';
            for (var i = 0; i < 20; i++) {
              await tester.drag(find.byType(MzOptionList), Offset(0, by));
              await tester.pumpAndSettle();
            }
            expect(tester.getRect(_option(label)).overlaps(view), isTrue);
            _expectFull(tester, 'at $label');
            for (var i = 0; i < 3; i++) {
              await tester.sendEventToBinding(
                PointerScrollEvent(
                  position: view.center,
                  scrollDelta: Offset(0, -by),
                ),
              );
              await tester.pumpAndSettle();
            }
            _expectFull(tester, 'at $label, by the wheel');
          }
        });
      }
    }

    testWidgets('$look: shows the current option from its first frame', (
      tester,
    ) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      await _show(
        tester,
        _options(500),
        current: 250,
        material: material,
        controller: controller,
      );
      controller.cursor.value = const MzCellPosition(
        row: 0,
        rowKey: 0,
        column: 'a',
        active: true,
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump();
        if (find.byType(MzOptionList).evaluate().isNotEmpty) break;
      }
      expect(_option('Option 250').hitTestable(), findsOneWidget);
    });

    testWidgets('$look: an arrow goes on from the focused option, however far '
        'the list was scrolled', (tester) async {
      final labels = _options(500);
      for (final by in [-8000.0, 8000.0]) {
        for (final (key, to) in [
          (LogicalKeyboardKey.arrowDown, 251),
          (LogicalKeyboardKey.arrowUp, 249),
        ]) {
          await _open(tester, labels, current: 250, material: material);
          final view = _view(tester);
          await tester.sendEventToBinding(
            PointerScrollEvent(
              position: view.center,
              scrollDelta: Offset(0, by),
            ),
          );
          await tester.pumpAndSettle();
          expect(_option('Option 250').hitTestable(), findsNothing);
          await tester.sendKeyEvent(key);
          await tester.pumpAndSettle();
          final reason = '${key.keyLabel} after scrolling by $by';
          expect(_option(labels[to]), findsOneWidget, reason: reason);
          expect(_focused(tester), labels[to], reason: reason);
          final option = tester.getRect(_option(labels[to]));
          expect(option.top, greaterThanOrEqualTo(view.top), reason: reason);
          expect(option.bottom, lessThanOrEqualTo(view.bottom), reason: reason);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
        }
      }
    });

    testWidgets('$look: random labels, text scales and values', (tester) async {
      for (final seed in fuzzSeeds(12)) {
        final random = Random(seed);
        final labels = [
          for (var i = 0; i < 25 + random.nextInt(60); i++)
            '$i ${'word ' * random.nextInt(12)}'.trim(),
        ];
        final current = random.nextInt(labels.length);
        final textScale = 1 + random.nextInt(5) * 0.5;
        final at =
            'seed $seed, ${labels.length} options, at $current, text '
            'scale $textScale';
        final picked = await _open(
          tester,
          labels,
          current: current,
          material: material,
          textScale: textScale,
        );
        final view = _view(tester);
        final option = tester.getRect(_option(labels[current]));
        // An option higher than the view shows as much as fits.
        expect(
          option.height > view.height / 2 ||
              (option.top >= view.top && option.bottom <= view.bottom),
          isTrue,
          reason: '$at: $option in $view',
        );
        _expectWhole(tester, labels, at);

        // The options fill the view.
        if (_option(labels.last).evaluate().isNotEmpty) {
          final last = tester.getRect(_option(labels.last));
          expect(last.bottom, greaterThan(view.bottom - 40), reason: at);
        }
        if (_option(labels.first).evaluate().isNotEmpty) {
          final first = tester.getRect(_option(labels.first));
          expect(first.top, lessThan(view.top + 40), reason: at);
        }

        // An arrow goes to the option beside, once it has shown the rest of one
        // that is higher than the view; at the first and the last it stays.
        var to = current;
        for (var i = 0; i < 12; i++) {
          final down = random.nextBool();
          await tester.sendKeyEvent(
            down ? LogicalKeyboardKey.arrowDown : LogicalKeyboardKey.arrowUp,
          );
          await tester.pumpAndSettle();
          final next = (to + (down ? 1 : -1)).clamp(0, labels.length - 1);
          final focused = _focused(tester);
          expect(
            focused == labels[next] ||
                focused == labels[to] &&
                    tester.getSize(_option(labels[to])).height > 150,
            isTrue,
            reason: '$at: ${down ? 'Down' : 'Up'} from $to to "$focused"',
          );
          to = labels.indexOf(focused);
        }
        _expectWhole(tester, labels, at);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(picked, [to], reason: at);
      }
    });
  }
}
