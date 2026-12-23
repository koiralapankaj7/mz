// Random edits against a model of the app's data: a cell changes when the user
// types another text or chooses another value and does not cancel, and then to
// just that; in any other case it keeps the very value it stored. The rows may
// move, scroll and build again under the open editor. The app may answer an end
// late, by keeping another value, or by giving the focus to another widget; its
// own value counts in a row's edit once it is another one than it was. A field
// that got the focus keeps it, also while a filter takes the row and gives it
// back.

import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';

import '../support/edit_routes.dart';
import '../support/fuzz_seeds.dart';

enum _Act { nothing, typeAndDeleteBack, change, changeBack, typeOver }

/// What happens to the table while the cell is open.
enum _Meanwhile { nothing, rebuild, answerLate, sortUp, sortDown, scroll }

/// What the app does as it hears of the end of a cell's edit.
enum _Answer {
  nothing,

  /// Stages the value the cell stores, whatever the user made of it.
  stageStored,

  /// Stages the user's value rounded, or stores it so when it stages nothing.
  round,
  moveFocus,
}

/// What an app that rounds keeps of a [value].
Object? _rounded(Object? value) => switch (value) {
  final double number => number.roundToDouble(),
  final DateTime time => time.copyWith(hour: 0, minute: 0, second: 0),
  final Duration time => Duration(hours: 1 + time.inHours),
  final String text => text.toUpperCase(),
  _ => value,
};

/// A cell: what the app has for it, and what the open edit of its row holds.
class _Cell {
  _Cell(this.stored);

  Object? stored;

  /// The value the app staged, if it did.
  (Object?,)? staged;

  /// What the user made of the cell, and what the app had for it then: whether
  /// it had staged a value, and which it had.
  (Object?, (bool, Object?))? _told;

  Object? get _own => staged == null ? stored : staged!.$1;

  Object? get value => _told == null ? _own : _told!.$1;

  void tell(Object? value) => _told = (value, (staged != null, _own));

  /// The table has what the app has now, which counts once it is another value.
  void seen() {
    if (_told case (_, (final wasStaged, final before))?
        when !sameStored(_own, before) || staged != null && !wasStaged) {
      _told = null;
    }
  }

  /// What the edit holds is written, unless it is [cancelled].
  void end({bool cancelled = false}) {
    if (!cancelled) stored = value;
    _told = staged = null;
  }
}

const _editsPerSeed = 4;

/// The ways out that go on in a row's edit, unless the user typed onto the
/// cell.
const _goOn = {
  WayOut.tab,
  WayOut.shiftTab,
  WayOut.appSwitchThenTab,
  WayOut.scrollAwayAndBackThenTab,
  WayOut.sortThenTab,
};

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
  final answer = pick([
    _Answer.nothing,
    _Answer.moveFocus,
    if (staging != Staging.none) _Answer.stageStored,
    if (kind.isText) _Answer.round,
  ]);
  final late = answer == .nothing && random.nextBool();
  // A rule the stored values break: it only stops a change to such a value.
  final refusesStored = !kind.isCheckbox && random.nextBool();
  final page = EditPage(
    tester,
    kind.column,
    stored: kind.stored,
    mode: mode,
    staging: staging,
    late: late,
    material: random.nextBool(),
    validate: (_, column, value) =>
        refusesStored && column.id == 'x' && sameStored(value, kind.stored)
        ? 'refused'
        : null,
    answer: answer == .nothing
        ? null
        : (page, event) {
            if (event is! MzCellEditEnd || event.columnId != 'x') return;
            final row = event.rowKey! as int;
            if (answer == .moveFocus) page.focusField();
            if (answer == .stageStored) page.stage(row, 'x', page.valueAt(row));
            if (answer == .round && event.changed) {
              final value = _rounded(event.value);
              page.stage(row, 'x', value);
              if (staging == Staging.none) page.rows[row]['x'] = value;
            }
          },
  );
  await page.pump();
  final model = [for (final row in page.rows) _Cell(row['x'])];
  final steps = [
    '${kind.name}, $mode, $staging, $answer${late ? ' late' : ''}',
    if (refusesStored) 'refuses the stored value',
  ];

  // The ends reported beside those of the starts.
  var extraEnds = 0;

  // What the app is still to do with the values it heard of.
  final due = <VoidCallback>[];

  Future<void> answerLate() async {
    await page.answerLate();
    for (final keep in due) {
      keep();
    }
    due.clear();
  }

  Future<void> meanwhile(int row) async {
    final what = pick(_Meanwhile.values);
    steps.add('  $what');
    switch (what) {
      case _Meanwhile.nothing:
      case _Meanwhile.rebuild:
        await page.rebuild();
      case _Meanwhile.answerLate:
        await answerLate();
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
    model[row].seen();
  }

  Future<void> press(String label) async {
    expect(find.text(label), findsWidgets);
    await tester.tap(find.text(label).last);
  }

  Future<void> edit() async {
    final row = random.nextInt(4);
    final into = pick(WayIn.values);
    var act = pick(_Act.values);
    final out = pick(WayOut.values.sublist(0, WayOut.unmount.index));
    steps.add('row $row $into $act $out');
    // The text the user leaves the editor with changes the cell to [typed].
    (Object?,)? typed;
    var ended = false;
    extraEnds = 0;
    final cell = model[row];

    // The app hears of [value], and keeps it or its own.
    void hears(Object? value) {
      final changed = !sameStored(value, cell.value);
      if (changed && mode == MzEditMode.row) cell.tell(value);
      void keep() {
        final kept = switch (answer) {
          .stageStored => cell.stored,
          .round when changed => _rounded(value),
          _ => value,
        };
        if (mode == MzEditMode.cell ||
            answer == .round && changed && staging == Staging.none) {
          cell.stored = kept;
        } else if (staging != Staging.none) {
          cell.staged = (kept,);
        }
      }

      late ? due.add(keep) : keep();
    }

    void rowEnds({bool cancelled = false}) {
      if (mode != MzEditMode.row) return;
      due.clear();
      cell.end(cancelled: cancelled);
    }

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
      hears(to);
      // A row edit reports a pick and goes on in the cell, unless the app takes
      // the focus from it.
      ended = mode != MzEditMode.row || answer == .moveFocus;
      ended ? rowEnds() : extraEnds++;
      cell.seen();
    }

    switch (act) {
      case _Act.typeOver || _Act.change || _Act.changeBack when page.canType:
        final (text, value) = kind.other!;
        await page.type(text);
        typed = text == page.draft.initialText ? null : (value,);
        if (act == _Act.changeBack && before != '7') {
          await page.type(before);
          typed = null;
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
        if (!sameStored(cell.value, chosen) || mode == MzEditMode.row) {
          picked(chosen);
        } else {
          ended = true;
        }
      case _Act.change || _Act.changeBack when kind.isCheckbox:
        for (final _ in [1, if (act == _Act.changeBack) 2]) {
          if (ended) break;
          await tester.sendKeyEvent(LogicalKeyboardKey.space);
          // The app's staging counts from the next build on.
          if (answer == .stageStored || random.nextBool()) await tester.pump();
          picked(!((cell.value as bool?) ?? false));
        }
      case _Act.change || _Act.changeBack when kind.stored is DateTime:
        if (!page.picking) await page.key(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();
        await press('15');
        await tester.pumpAndSettle();
        await press('OK');
        await tester.pumpAndSettle();
        picked((cell.value! as DateTime).copyWith(day: 15));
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
      final goesOn = _goOn.contains(out) && !page.draft.entering;
      await page.leave(stays ? WayOut.codeEnd : out);
      if (out == WayOut.escape) {
        rowEnds(cancelled: true);
      } else {
        hears(typed == null ? cell.value : typed.$1);
        // A row that ends with the cell has what the user made of it when the
        // app stages another value in a new map: no build gave it that yet.
        if (goesOn || staging != Staging.newMap) cell.seen();
        if (!goesOn) rowEnds();
        if (random.nextBool()) await answerLate();
        cell.seen();
      }
    }
    if (answer == .moveFocus || !ended && toField.contains(out)) {
      expect(page.outsideFocused, isTrue);
      await page.filterOut(row);
      page.unsort();
      await page.settle();
      expect(page.outsideFocused, isTrue);
    }
    // A row edit goes on in the next cell.
    page.controller.endEdit();
    await page.settle();
    rowEnds();
    await answerLate();
  }

  String? wrong;
  for (var i = 0; i < _editsPerSeed && wrong == null; i++) {
    await page.reset();
    try {
      await edit();
    } on TestFailure catch (failure) {
      wrong = failure.message;
    }
    for (final (id, cell) in model.indexed) {
      if (!sameStored(page.heldAt(id), cell.value)) {
        wrong = 'row $id holds ${page.heldAt(id)}, not ${cell.value}';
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
      if (random.nextBool()) {
        page.save();
        for (final cell in model) {
          cell.end();
        }
      }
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
