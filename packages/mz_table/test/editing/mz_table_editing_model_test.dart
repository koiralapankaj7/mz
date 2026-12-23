// Random edits against a model of the app's data: a cell changes when the user
// types another text or chooses another value and does not cancel, and then to
// just that; in any other case it keeps the very value it stored.

import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';

import '../support/edit_routes.dart';
import '../support/fuzz_seeds.dart';

enum _Act { nothing, typeAndDeleteBack, change, typeOver }

const _editsPerSeed = 4;

/// Runs one seed; returns what went wrong first, with the steps up to it.
Future<String?> _run(WidgetTester tester, int seed) async {
  final random = Random(seed);
  T pick<T>(List<T> from) => from[random.nextInt(from.length)];
  final kind = pick(editKinds);
  final mode = pick([MzEditMode.cell, MzEditMode.row]);
  // A rule the stored values break: it only stops a change to such a value.
  final refusesStored = !kind.isCheckbox && random.nextBool();
  final page = EditPage(
    tester,
    kind.column,
    stored: kind.stored,
    mode: mode,
    material: random.nextBool(),
    validate: (_, column, value) =>
        refusesStored && column.id == 'x' && sameStored(value, kind.stored)
        ? 'refused'
        : null,
  );
  await page.pump();
  final model = [for (final row in page.rows) row['x']];
  final steps = ['${kind.name}, $mode, refuses stored: $refusesStored'];

  // The ends reported beside those of the starts.
  var extraEnds = 0;

  Future<void> edit() async {
    final row = random.nextInt(4);
    final into = pick(WayIn.values);
    var act = pick(_Act.values);
    final out = pick(WayOut.values.sublist(0, WayOut.unmount.index));
    steps.add('row $row $into $act $out');
    // What the edit makes of the cell, and whether that already ended it.
    var value = model[row];
    var ended = false;
    extraEnds = 0;
    if (act == _Act.typeOver && kind.isText) {
      await page.typeOnto(row);
    } else {
      await page.open(into, row: row);
      // Code opens a cell without a start.
      if (into == WayIn.code) extraEnds++;
      if (act == _Act.typeOver) act = _Act.change;
    }
    final before = page.draft.text?.text ?? '';
    switch (act) {
      case _Act.typeOver || _Act.change when page.canType:
        final (text, typed) = kind.other!;
        await page.type(text);
        value = typed;
      case _Act.typeAndDeleteBack when page.canType:
        await page.type('${before}1');
        await page.type(before);
      case _Act.change when kind.isChoice:
        final (label, picked) = kind.other!;
        if (!page.picking) await page.key(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();
        await tester.tap(find.text(label).last);
        await page.settle();
        value = picked;
        ended = mode == MzEditMode.cell;
        // A row edit reports a pick and goes on in the cell.
        if (!ended) extraEnds++;
      case _Act.change when kind.isCheckbox:
        await page.key(LogicalKeyboardKey.space);
        await page.settle();
        value = !((value as bool?) ?? false);
        ended = mode == MzEditMode.cell;
        if (!ended) extraEnds++;
      case _:
    }
    if (!ended) {
      // Up and Down stay in a row edit; Enter opens a picker in cell mode.
      final stays =
          out == WayOut.arrowDown && mode == MzEditMode.row ||
          out == WayOut.enter && mode == MzEditMode.cell && !page.canType;
      await page.leave(stays ? WayOut.codeEnd : out);
      if (out == WayOut.escape) value = model[row];
    }
    // A row edit goes on in the next cell.
    page.controller.endEdit();
    await page.settle();
    model[row] = value;
  }

  String? wrong;
  for (var i = 0; i < _editsPerSeed && wrong == null; i++) {
    await page.reset();
    try {
      await edit();
    } on TestFailure catch (failure) {
      wrong = failure.message;
    }
    for (final (id, value) in model.indexed) {
      if (!sameStored(page.valueAt(id), value)) {
        wrong = 'row $id holds ${page.valueAt(id)}, not $value';
      }
    }
    final starts = page.events.whereType<MzCellEditStart>().length;
    if (starts + extraEnds != page.ends.length) {
      wrong ??= '$starts + $extraEnds edits, ${page.ends.length} ended';
    }
    if (page.draft.cell case final cell?) {
      wrong ??= 'still open: $cell, ${page.draft.error}';
    }
    if (page.pending.isNotEmpty) wrong ??= 'left staged: ${page.pending}';
  }
  await page.close();
  return wrong == null ? null : 'seed $seed: $wrong\n  ${steps.join('\n  ')}';
}

void main() {
  testWidgets('random edits write what the user did and nothing else', (
    tester,
  ) async {
    final wrong = <String>[
      for (final seed in fuzzSeeds(30)) ?await _run(tester, seed),
    ];
    expect(
      wrong,
      isEmpty,
      reason: '${wrong.length} seeds\n${wrong.join('\n')}',
    );
  });
}
