// A long choice list: every option has the height its label needs, whatever
// the text scale; the list opens with the current option in view and builds
// the options in view only.

import 'dart:math';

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
        size: const Size(800, 600),
        textScaler: TextScaler.linear(textScale),
      ),
      child: material ? MzMaterialTableTheme(child: table) : table,
    ),
    size: const Size(800, 600),
  );
}

/// Opens the choice list of the cell; returns the options picked from then on.
Future<List<Object?>> _open(
  WidgetTester tester,
  List<String> labels, {
  required int current,
  required bool material,
  double textScale = 1,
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
        paragraph.getMaxIntrinsicHeight(paragraph.size.width) - 0.5,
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
      final labels = [for (var i = 0; i < 100000; i++) 'Option $i'];
      for (final current in [0, 50000, 99999]) {
        await _open(tester, labels, current: current, material: material);
        expect(_built.length, lessThan(60), reason: 'opens at $current');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }
    });

    testWidgets('$look: options may go while it is open', (tester) async {
      List<String> options(int count) => [
        for (var i = 0; i < count; i++) 'Option $i',
      ];
      await _open(tester, options(60), current: 59, material: material);
      _expectWhole(tester, options(60), 'of 60');
      await _show(
        tester,
        options(30),
        current: 29,
        material: material,
        controller: tester.widget<MzTable>(find.byType(MzTable)).controller,
      );
      await tester.pumpAndSettle();
      _expectWhole(tester, options(30), 'of 30');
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
