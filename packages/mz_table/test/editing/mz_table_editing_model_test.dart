// Random edits against a model of the app's data: a cell changes when the user
// types another text or chooses another value and does not cancel, and then to
// just that; in any other case it keeps the very value it stored. The rows may
// move, scroll and build again under the open editor. The app may answer an end
// late, by keeping another value, or by giving the focus to another widget; in
// a row's edit its value counts when it answers before the table builds, and
// one that another user stores later takes nothing from the user. A field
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
enum _Meanwhile {
  nothing,
  rebuild,
  answerLate,

  /// Another user's value comes in.
  theirs,
  sortUp,
  sortDown,
  scroll,
}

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

/// What a cell that holds [held] has once the user typed [value] onto it: a
/// typed day leaves the cell its time of day.
Object? _onDayOf(Object? value, Object? held) => switch ((value, held)) {
  (DateTime(:final year, :final month, :final day), final DateTime held) =>
    held.copyWith(year: year, month: month, day: day),
  _ => value,
};

/// A cell: what the app has for it, and what the open edit of its row holds.
class _Cell {
  _Cell(this.stored);

  Object? stored;

  /// The value the app staged, if it did.
  (Object?,)? staged;

  /// What the user made of the cell, until the app answers.
  (Object?,)? _made;

  /// What the app stored and had staged as it heard of that, until the table
  /// builds.
  ({Object? stored, (Object?,)? staged})? _heard;

  /// Whether the app answered in the open edit with what it stores.
  bool _storesItself = false;

  Object? get value => (_made ?? staged ?? (stored,)).$1;

  void tell(Object? value) {
    _made = (value,);
    _heard = (stored: stored, staged: staged);
  }

  /// The table has what the app has now. When it was not [built] since the app
  /// heard of a value, only a change tells that the app answered.
  void seen({bool built = true}) {
    final heard = _heard;
    var answered = staged != null;
    if (heard != null) {
      if (staged == null && heard.staged == null) {
        _storesItself |= !sameStored(stored, heard.stored);
        answered = _storesItself;
      } else {
        answered =
            built && staged != null ||
            (staged == null) != (heard.staged == null) ||
            !sameStored(staged?.$1, heard.staged?.$1);
      }
    }
    if (answered) _made = null;
    if (built) _heard = null;
  }

  /// What the edit holds is written, unless it is [cancelled].
  void end({bool cancelled = false}) {
    if (!cancelled) stored = value;
    _made = _heard = staged = null;
    _storesItself = false;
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
  // A row's edit goes on from cell to cell: it has the most to go wrong.
  final mode = pick([...MzEditMode.values, MzEditMode.row]);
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

  Future<void> meanwhile(int row, {bool touched = true}) async {
    final what = pick(_Meanwhile.values);
    steps.add('  $what');
    switch (what) {
      case _Meanwhile.nothing:
      case _Meanwhile.rebuild:
        await page.rebuild();
      case _Meanwhile.answerLate:
        await answerLate();
      case _Meanwhile.theirs:
        // An open checkbox shows what it started from until it is toggled.
        if (kind.isCheckbox && !touched) break;
        await tester.pump();
        model[row].seen();
        final other = kind.other?.$2 ?? false;
        final value = pick([kind.stored, other, _rounded(other)]);
        page.rows[row]['x'] = model[row].stored = value;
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
    WayOut wayOut() => mode == MzEditMode.row && random.nextBool()
        ? pick(_goOn.toList())
        : pick(WayOut.values.sublist(0, WayOut.unmount.index));
    var out = wayOut();
    steps.add('row $row $into $act $out');
    var ended = false;
    extraEnds = 0;
    final cell = model[row];

    // The app hears of [value], and keeps it or its own.
    void hears(Object? value) {
      final changed = !sameStored(value, cell.value);
      // A row that ends with the cell has the value it was built with when this
      // app stages what it stores in a new map just then.
      final another = answer == .stageStored && staging == Staging.newMap;
      if (mode == MzEditMode.row && (changed || another)) cell.tell(value);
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

    void picked(Object? to) {
      hears(to);
      // A row edit reports a pick and goes on in the cell, unless the app takes
      // the focus from it.
      ended = mode != MzEditMode.row || answer == .moveFocus;
      ended ? rowEnds() : extraEnds++;
      cell.seen();
    }

    // The user does [act] in the open cell and leaves it by [out]. Returns
    // whether the edit went on in another cell.
    Future<bool> turn() async {
      // The text the user leaves the editor with changes the cell to [typed].
      (Object?,)? typed;
      final before = page.draft.text?.text ?? '';
      final opened = cell.value;
      final picking = page.picking;
      await meanwhile(row, touched: false);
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
          // The option that the list opened on is no change, also when another
          // value came in since.
          picked(sameStored(opened, chosen) ? cell.value : chosen);
        case _Act.change || _Act.changeBack when kind.isCheckbox:
          for (final _ in [1, if (act == _Act.changeBack) 2]) {
            if (ended) break;
            await tester.sendKeyEvent(LogicalKeyboardKey.space);
            // What an app makes of a value counts from the next build on.
            final builds = answer == .stageStored || late;
            if (builds || random.nextBool()) await tester.pump();
            picked(!((cell.value as bool?) ?? false));
          }
        case _Act.change || _Act.changeBack when kind.stored is DateTime:
          if (!page.picking) await page.key(LogicalKeyboardKey.space);
          await tester.pumpAndSettle();
          await press('15');
          await tester.pumpAndSettle();
          await press('OK');
          await tester.pumpAndSettle();
          // The day is one of the month that the calendar opened on; the time
          // of day stays the cell's.
          final held = cell.value! as DateTime;
          final from = picking ? opened! as DateTime : held;
          final DateTime(:year, :month, :day) = from;
          // As with an option: the day that the calendar opened on is no
          // change, also when another value came in since.
          picked(
            day == 15 ? held : held.copyWith(year: year, month: month, day: 15),
          );
        case _:
      }
      if (ended) return false;
      if (random.nextBool()) await meanwhile(row);
      // Up and Down stay in a row edit; Enter opens a picker in cell mode; a
      // sort can put the row where the user taps.
      final stays =
          out == WayOut.arrowDown && mode == MzEditMode.row ||
          out == WayOut.enter && mode != MzEditMode.row && !page.canType ||
          out == WayOut.tapOtherCell && page.idAt(4) == row;
      // An app that takes the focus ends the edit, a row's too.
      final goesOn =
          _goOn.contains(out) && !page.draft.entering && answer != .moveFocus;
      final way = stays ? WayOut.codeEnd : out;
      // Escape on a cell's picker is its edit's: only a row's goes on.
      final escapes = mode != MzEditMode.row && page.escapesFor(way);
      await page.leave(way);
      if (escapes || out == WayOut.escape) {
        // This app stages what it stores at every end.
        if (answer == .stageStored) cell.staged = (cell.stored,);
        rowEnds(cancelled: true);
        return false;
      }
      hears(typed == null ? cell.value : _onDayOf(typed.$1, cell.value));
      // A row that ends with the cell has what the user made of it when the
      // app stages another value in a new map: no build gave it that yet.
      if (goesOn || staging != Staging.newMap) cell.seen(built: goesOn);
      if (!goesOn) rowEnds();
      if (random.nextBool()) await meanwhile(row);
      return goesOn;
    }

    // In a row's edit the user comes back to the cell, which has what the app
    // made of it.
    while (await turn() && mode == MzEditMode.row && random.nextInt(3) > 0) {
      await page.key(LogicalKeyboardKey.tab, shift: out != WayOut.shiftTab);
      await page.settle();
      act = pick(_Act.values);
      out = wayOut();
      steps.add('  back $act $out');
      expect(page.isOpen(row), isTrue);
      expect(sameStored(page.draft.value, cell.value), isTrue, reason: 'back');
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
