// Random edits against a model of the app's data: a cell changes when the user
// types another text or chooses another value and does not cancel, and then to
// just that; in any other case it keeps the very value it stored. The rows may
// move, scroll and build again under the open editor.

import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';

import '../support/edit_routes.dart';
import '../support/fuzz_seeds.dart';

enum _Act { nothing, typeAndDeleteBack, change, changeBack, typeOver }

/// What happens to the table while the cell is open.
enum _Meanwhile { nothing, rebuild, sortUp, sortDown, scroll }

const _editsPerSeed = 4;

/// The ways out that end a row's edit: an app that stages nothing hears of its
/// values then, of the cell left last.
const _endOfRow = [
  WayOut.enter,
  WayOut.escape,
  WayOut.tapOtherCell,
  WayOut.tapOutside,
  WayOut.focusOutside,
  WayOut.codeEnd,
  WayOut.tapHeader,
];

/// Runs one seed; returns what went wrong first, with the steps up to it.
Future<String?> _run(WidgetTester tester, int seed) async {
  final random = Random(seed);
  T pick<T>(List<T> from) => from[random.nextInt(from.length)];
  final kind = pick(editKinds);
  final mode = pick(MzEditMode.values);
  final staging = switch (mode) {
    MzEditMode.cell => Staging.none,
    MzEditMode.row => pick(Staging.values),
    MzEditMode.batch => pick([Staging.inPlace, Staging.newMap]),
  };
  // A rule the stored values break: it only stops a change to such a value.
  final refusesStored = !kind.isCheckbox && random.nextBool();
  final page = EditPage(
    tester,
    kind.column,
    stored: kind.stored,
    mode: mode,
    staging: staging,
    material: random.nextBool(),
    validate: (_, column, value) =>
        refusesStored && column.id == 'x' && sameStored(value, kind.stored)
        ? 'refused'
        : null,
  );
  await page.pump();
  final model = [for (final row in page.rows) row['x']];
  final steps = [
    '${kind.name}, $mode, $staging, refuses stored: $refusesStored',
  ];

  // The ends reported beside those of the starts.
  var extraEnds = 0;

  Future<void> meanwhile(int row) async {
    final what = pick(_Meanwhile.values);
    steps.add('  $what');
    switch (what) {
      case _Meanwhile.nothing:
      case _Meanwhile.rebuild:
        await page.rebuild();
      case _Meanwhile.sortUp:
        await page.sort(from: row);
      case _Meanwhile.sortDown:
        await page.sort();
      case _Meanwhile.scroll:
        // A scroll closes an open list, as in any menu.
        if (page.picking) break;
        await page.scrollTo(1500);
        await page.scrollTo(0);
    }
  }

  Future<void> press(String label) async {
    expect(find.text(label), findsWidgets);
    await tester.tap(find.text(label).last);
  }

  Future<void> edit() async {
    final row = random.nextInt(4);
    final into = pick(WayIn.values);
    var act = pick(_Act.values);
    final out = staging == Staging.none && mode == MzEditMode.row
        ? pick(_endOfRow)
        : pick(WayOut.values.sublist(0, WayOut.unmount.index));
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
    await meanwhile(row);
    void picked(Object? to) {
      value = to;
      ended = mode != MzEditMode.row;
      // A row edit reports a pick and goes on in the cell.
      if (!ended) extraEnds++;
    }

    switch (act) {
      case _Act.typeOver || _Act.change || _Act.changeBack when page.canType:
        final (text, typed) = kind.other!;
        await page.type(text);
        value = typed;
        if (act == _Act.changeBack && before != '7') {
          await page.type(before);
          value = model[row];
        }
      case _Act.typeAndDeleteBack when page.canType:
        await page.type('${before}1');
        await page.type(before);
      case _Act.change || _Act.changeBack when kind.isChoice:
        final (label, chosen) = kind.other!;
        if (!page.picking) await page.key(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();
        await press(label);
        await page.settle();
        // Another option once more is no change.
        if (!sameStored(model[row], chosen) || mode == MzEditMode.row) {
          picked(chosen);
        } else {
          ended = true;
        }
      case _Act.change || _Act.changeBack when kind.isCheckbox:
        for (final _ in [1, if (act == _Act.changeBack) 2]) {
          if (ended) break;
          await tester.sendKeyEvent(LogicalKeyboardKey.space);
          if (random.nextBool()) await tester.pump();
          picked(!((value as bool?) ?? false));
        }
      case _Act.change || _Act.changeBack when kind.fifteenth != null:
        if (!page.picking) await page.key(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();
        await press('15');
        await tester.pumpAndSettle();
        await press('OK');
        await tester.pumpAndSettle();
        picked(kind.fifteenth!(model[row]! as DateTime));
      case _:
    }
    if (!ended) {
      if (random.nextBool()) await meanwhile(row);
      // Up and Down stay in a row edit; Enter opens a picker in cell mode; a
      // sort can put the row where the user taps.
      final stays =
          out == WayOut.arrowDown && mode == MzEditMode.row ||
          out == WayOut.enter && mode != MzEditMode.row && !page.canType ||
          out == WayOut.tapOtherCell && page.idAt(4) == row;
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
      if (!sameStored(page.heldAt(id), value)) {
        wrong = 'row $id holds ${page.heldAt(id)}, not $value';
      }
    }
    final starts = page.events.whereType<MzCellEditStart>().length;
    if (starts + extraEnds != page.ends.length) {
      wrong ??= '$starts + $extraEnds edits, ${page.ends.length} ended';
    }
    if (page.draft.cell case final cell?) {
      wrong ??= 'still open: $cell, ${page.draft.error}';
    }
    if (mode == MzEditMode.batch) {
      if (random.nextBool()) page.save();
    } else if (page.pending.isNotEmpty) {
      wrong ??= 'left staged: ${page.pending}';
    }
    page.unsort();
    await tester.pump();
  }
  await page.close();
  return wrong == null ? null : 'seed $seed: $wrong\n  ${steps.join('\n  ')}';
}

void main() {
  testWidgets('random edits write what the user did and nothing else', (
    tester,
  ) async {
    final wrong = <String>[
      for (final seed in fuzzSeeds(60)) ?await _run(tester, seed),
    ];
    expect(
      wrong,
      isEmpty,
      reason: '${wrong.length} seeds\n${wrong.join('\n')}',
    );
  });
}
