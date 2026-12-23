// A row's edit holds what the user made of its cells until it ends: what the
// app staged of that, and the rest as the app was told of it.

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import '../support/clipboard_harness.dart';
import '../support/edit_harness.dart';
import '../support/edit_routes.dart';

typedef _Step = Future<void> Function(EditPage page);

MzColumn _notes(Object? Function(int) read) => MzColumn(
  id: 'x',
  title: 'X',
  width: const MzColumnWidth.fixed(150),
  text: (r) => '${read(r)}',
  editor: textEditor,
);

MzColumn _options(Object? Function(int) read) => typedColumn(
  MzColumnType.choice<String>(
    value: (r) => read(r) as String?,
    options: const ['open', 'closed', 'held'],
    editable: true,
  ),
);

/// Picks the option [down] places below the one the list opens on.
_Step _choose(int down) => (page) async {
  if (!page.picking) await page.key(LogicalKeyboardKey.space);
  for (var i = 0; i < down; i++) {
    await page.key(LogicalKeyboardKey.arrowDown);
  }
  await page.key(LogicalKeyboardKey.enter);
  await page.settle();
};

/// Whether the user picks the day after the one the picker opens on, or closes
/// it.
bool _picksADay = false;

Future<void> _pickNextDay(EditPage page) async {
  _picksADay = true;
  await page.key(LogicalKeyboardKey.space);
  await page.settle();
  _picksADay = false;
}

/// A cell of a kind, two changes the user makes of it one after the other, and
/// what the row's edit holds after each.
typedef _Kind = ({
  EditColumn column,
  Object? stored,
  _Step first,
  Object? one,
  _Step second,
  Object? two,
});

final _kinds = <String, _Kind>{
  'a checkbox': (
    column: checkboxColumn,
    stored: false,
    first: (page) => page.key(LogicalKeyboardKey.space),
    one: true,
    second: (page) => page.key(LogicalKeyboardKey.space),
    two: false,
  ),
  'an option': (
    column: _options,
    stored: 'open',
    first: _choose(1),
    one: 'closed',
    second: _choose(1),
    two: 'held',
  ),
  'a text': (
    column: _notes,
    stored: 'a',
    first: (page) => page.type('b'),
    one: 'b',
    second: (page) async {
      await page.type('${page.draft.text!.text}c');
      await page.key(LogicalKeyboardKey.tab);
      await page.key(LogicalKeyboardKey.tab, shift: true);
    },
    two: 'bc',
  ),
  'a date': (
    column: dateColumn,
    stored: DateTime(2026, 3, 4, 10, 30),
    first: _pickNextDay,
    one: DateTime(2026, 3, 5, 10, 30),
    second: _pickNextDay,
    two: DateTime(2026, 3, 6, 10, 30),
  ),
};

/// The ways to go on to another cell of the row, and back.
final _on = <String, (_Step, _Step)>{
  'Tab': (
    (page) => page.key(LogicalKeyboardKey.tab),
    (page) => page.key(LogicalKeyboardKey.tab, shift: true),
  ),
  'Shift+Tab': (
    (page) => page.key(LogicalKeyboardKey.tab, shift: true),
    (page) => page.key(LogicalKeyboardKey.tab),
  ),
  'a press': ((page) => page.tap(2, 'z'), (page) => page.tap(2, 'x')),
};

void main() {
  /// Opens the cell of row 2 in a row edit.
  Future<EditPage> open(
    WidgetTester tester,
    EditColumn column, {
    Object? stored,
    Staging staging = Staging.none,
    WayIn into = WayIn.tabFromLeft,
    void Function(EditPage page, MzCellEditEvent event)? answer,
  }) async {
    final page = EditPage(
      tester,
      column,
      stored: stored,
      mode: MzEditMode.row,
      staging: staging,
      picker: (_, details) async => _picksADay
          ? details.initialDate.copyWith(day: details.initialDate.day + 1)
          : null,
      answer: answer,
    );
    addTearDown(page.close);
    await page.pump();
    await page.open(into);
    page.events.clear();
    return page;
  }

  for (final staging in Staging.values) {
    group('with an app that stages ${staging.name}, the row holds', () {
      for (final MapEntry(key: name, value: kind) in _kinds.entries) {
        for (final MapEntry(key: way, value: (goOn, back)) in _on.entries) {
          testWidgets('$name after $way, to its end', (tester) async {
            final page = await open(
              tester,
              kind.column,
              stored: kind.stored,
              staging: staging,
            );
            await kind.first(page);
            await goOn(page);
            await page.settle();
            expect(page.isOpen(), isFalse);
            expect(page.draft.cell?.rowKey, 2);
            await page.key(LogicalKeyboardKey.enter);
            expect(page.rowEnds.single.values, {'x': kind.one});
            expect(page.valueAt(2), kind.one);
          });

          testWidgets('$name after $way and back, where the next change '
              'starts from', (tester) async {
            final page = await open(
              tester,
              kind.column,
              stored: kind.stored,
              staging: staging,
            );
            await kind.first(page);
            await goOn(page);
            await page.settle();
            await back(page);
            await page.settle();
            expect(page.isOpen(), isTrue);
            expect(page.draft.initialValue, kind.one);
            page.events.clear();
            await kind.second(page);
            final end = page.ends.firstWhere((end) => end.columnId == 'x');
            expect((end.oldValue, end.value), (kind.one, kind.two));
            await page.key(LogicalKeyboardKey.enter);
            expect(
              page.rowEnds.single.values,
              kind.two == kind.stored ? isEmpty : {'x': kind.two},
            );
          });
        }
      }

      testWidgets('nothing once Escape or code ended it', (tester) async {
        for (final way in [WayOut.escape, WayOut.codeEnd]) {
          final page = await open(
            tester,
            checkboxColumn,
            stored: false,
            staging: staging,
          );
          await page.key(LogicalKeyboardKey.space);
          await page.key(LogicalKeyboardKey.tab);
          if (way == WayOut.escape) {
            await page.key(LogicalKeyboardKey.escape);
            expect(page.rowEnds.single.cancelled, isTrue);
            expect(page.rowEnds.single.values, {'x': true});
          } else {
            page.controller.endEdit(cancel: true);
            page.pending = {};
            await page.rebuild();
          }
          expect(page.draft.reported.value, isEmpty);
          await page.open(WayIn.f2);
          expect(page.draft.value, isFalse, reason: way.name);
          page.events.clear();
          await page.key(LogicalKeyboardKey.enter);
          expect(page.rowEnds.single.values, isEmpty);
        }
      });
    });
  }

  testWidgets('a value the app does not stage shows in the cell left', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final page = await open(tester, _notes, stored: 'a');
    await page.type('b');
    await page.key(LogicalKeyboardKey.tab);
    await page.settle();
    expect(find.semantics.byLabel(RegExp('^b')), findsOne);
    await page.key(LogicalKeyboardKey.escape);
    await page.settle();
    expect(find.semantics.byLabel(RegExp('^b')), findsNothing);
    semantics.dispose();
  });

  testWidgets('a value the app does not stage is what a copy takes', (
    tester,
  ) async {
    final clip = TestClipboard()..install(tester);
    final page = await open(tester, checkboxColumn, stored: false);
    await page.key(LogicalKeyboardKey.space);
    Actions.invoke(
      tester.element(find.byType(MzCellCheckboxEditor)),
      const MzCopyIntent(),
    );
    await tester.pump();
    expect(clip.text, '\u2713');
  });

  testWidgets('a value the app does not stage is in the tooltip', (
    tester,
  ) async {
    final page = EditPage(
      tester,
      _notes,
      stored: 'a',
      mode: MzEditMode.row,
      staging: Staging.none,
      tooltips: MzCellTooltips(
        waitDuration: Duration.zero,
        overflow: true,
        builder: (_, details) => Text(
          '${details.isDirty ? 'Changed' : 'Stored'} ${details.message}',
        ),
      ),
    );
    addTearDown(page.close);
    await page.pump();
    await page.open(WayIn.tabFromLeft);
    final long = 'b' * 60;
    await page.type(long);
    await page.key(LogicalKeyboardKey.tab);
    await page.settle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: page.cellAt(2, 'x'));
    await tester.pump();
    await page.settle();
    expect(find.text('Changed $long'), findsOne);
    await mouse.moveTo(Offset.zero);
    await page.turnEditing(on: false);
    await page.settle();
    await mouse.moveTo(page.cellAt(2, 'x'));
    await tester.pump();
    await page.settle();
    expect(find.textContaining('Changed'), findsNothing);
  });

  testWidgets('a row holds what the user made of it as code goes to another of '
      'its cells', (tester) async {
    final page = await open(tester, checkboxColumn, stored: false);
    await page.key(LogicalKeyboardKey.space);
    page.controller.cursor.value = const MzCellPosition(
      row: 2,
      rowKey: 2,
      column: 'z',
      active: true,
    );
    await page.settle();
    expect(page.draft.cell?.column, 'z');
    expect(page.rowEnds, isEmpty);
    await page.key(LogicalKeyboardKey.enter);
    expect(page.rowEnds.single.values, {'x': true});
  });

  testWidgets(
    'a row ends with what the user made of it when the next cell does '
    'not open',
    (tester) async {
      var opens = true;
      final page = EditPage(
        tester,
        checkboxColumn,
        stored: false,
        mode: MzEditMode.row,
        staging: Staging.none,
        navigation: MzTableNavigation.cells(
          canActivate: (cell) => opens || cell.column == 'x',
        ),
        answer: (_, event) {
          if (event is MzCellEditEnd && event.reason == .tab) opens = false;
        },
      );
      addTearDown(page.close);
      await page.pump();
      await page.open(WayIn.f2);
      await page.key(LogicalKeyboardKey.space);
      await page.key(LogicalKeyboardKey.tab);
      expect(page.draft.cell, isNull);
      expect(page.rowEnds.single.values, {'x': true});
    },
  );

  testWidgets('a row ends with what the user made of it at a press on the '
      'header, though its editor is scrolled away', (tester) async {
    final page = await open(tester, checkboxColumn, stored: false);
    await page.key(LogicalKeyboardKey.space);
    final header = page.cellAt(0, 'z') - const Offset(0, 32);
    await page.scrollTo(1500);
    expect(find.byType(MzCellCheckboxEditor), findsNothing);
    await tester.tapAt(header);
    await page.settle();
    expect(page.draft.cell, isNull);
    expect(page.rowEnds.single.values, {'x': true});
  });

  testWidgets('a row does not hold what the user made of another', (
    tester,
  ) async {
    final page = await open(tester, checkboxColumn, stored: false);
    await page.key(LogicalKeyboardKey.space);
    page.controller.cursor.value = const MzCellPosition(
      row: 3,
      rowKey: 3,
      column: 'x',
      active: true,
    );
    await page.settle();
    expect(page.draft.value, isFalse);
    await page.key(LogicalKeyboardKey.enter);
    expect(page.rowEnds.single.values, isEmpty);
  });

  group('the app answers for a cell', () {
    MzColumn amount(Object? Function(int) read) => typedColumn(
      MzColumnType.number(
        value: (r) => read(r) as num?,
        decimals: 3,
        editable: true,
      ),
    );

    /// How the app keeps what it makes of a value.
    final keeps = <String, (Staging, void Function(EditPage, Object?))>{
      'stores': (Staging.none, (page, value) => page.rows[2]['x'] = value),
      'stages in place': (
        Staging.inPlace,
        (page, value) => page.stage(2, 'x', value),
      ),
      'stages in a new map': (
        Staging.newMap,
        (page, value) => page.stage(2, 'x', value),
      ),
    };

    /// What the app makes of a value, two texts that it makes the same of, and
    /// that.
    final makes = <String, (num Function(num), String, String, num)>{
      'rounded': (
        (value) => (value * 100).round() / 100,
        '1.239',
        '1.238',
        1.24,
      ),
      'at most 100': ((value) => value > 100 ? 100 : value, '120', '150', 100),
    };

    for (final MapEntry(key: how, value: (staging, keep)) in keeps.entries) {
      for (final MapEntry(key: what, value: (make, one, two, made))
          in makes.entries) {
        /// Opens a cell that stores 5.
        Future<EditPage> openAmount(WidgetTester tester) => open(
          tester,
          amount,
          stored: 5,
          staging: staging,
          answer: (page, event) {
            if (event is MzCellEditEnd &&
                event.columnId == 'x' &&
                event.changed) {
              keep(page, make(event.value! as num));
            }
          },
        );

        Future<void> correct(EditPage page) async {
          await page.type(one);
          await page.key(LogicalKeyboardKey.tab);
          await page.key(LogicalKeyboardKey.tab, shift: true);
          await page.settle();
          expect(page.draft.value, made);
          expect(page.draft.text?.text, made.toStringAsFixed(3));
          await page.type(two);
        }

        testWidgets('with a value it $how $what, twice the same', (
          tester,
        ) async {
          final page = await openAmount(tester);
          await correct(page);
          await page.key(LogicalKeyboardKey.tab);
          await page.key(LogicalKeyboardKey.enter);
          expect(
            page.rowEnds.single.values,
            staging == Staging.none ? isEmpty : {'x': made},
          );
          expect(page.valueAt(2), made);
        });

        testWidgets('with a value it $how $what, as the row ends', (
          tester,
        ) async {
          final page = await openAmount(tester);
          await page.type(one);
          await page.key(LogicalKeyboardKey.enter);
          // A new map has not reached the table yet.
          final seen = staging != Staging.newMap;
          expect(page.valueAt(2), seen ? made : num.parse(one));
        });

        testWidgets('with a value it $how $what, the same again as the row '
            'ends', (tester) async {
          final page = await openAmount(tester);
          await correct(page);
          await page.key(LogicalKeyboardKey.enter);
          // Only of a column that the app stores the table knows more than the
          // value, which is the same.
          final seen = staging == Staging.none;
          expect(page.valueAt(2), seen ? made : num.parse(two));
        });

        testWidgets('with a value it $how $what, the one it has', (
          tester,
        ) async {
          final page = await openAmount(tester);
          page.rows[2]['x'] = made;
          await page.rebuild();
          await page.type(two);
          await page.key(LogicalKeyboardKey.tab);
          await page.key(LogicalKeyboardKey.enter);
          // Storing it looks like no answer.
          final seen = staging != Staging.none;
          expect(page.valueAt(2), seen ? made : num.parse(two));
        });
      }
    }

    for (final staging in [Staging.inPlace, Staging.newMap]) {
      testWidgets('with the value it staged before (${staging.name})', (
        tester,
      ) async {
        final page = await open(
          tester,
          checkboxColumn,
          stored: false,
          staging: staging,
          answer: (page, event) {
            if (event is MzCellEditEnd && event.columnId == 'x') {
              page.stage(2, 'x', true);
            }
          },
        );
        for (var toggle = 0; toggle < 2; toggle++) {
          await page.key(LogicalKeyboardKey.space);
          await page.settle();
          expect(page.draft.value, isTrue);
        }
        await page.key(LogicalKeyboardKey.enter);
        expect(page.rowEnds.single.values, {'x': true});
      });
    }

    testWidgets('by staging it no more, with the value it stores', (
      tester,
    ) async {
      final page = await open(
        tester,
        amount,
        stored: 1,
        staging: Staging.newMap,
        answer: (page, event) {
          if (event is MzCellEditEnd && event.value == 1.001) page.pending = {};
        },
      );
      await page.type('7');
      await page.key(LogicalKeyboardKey.tab);
      await page.key(LogicalKeyboardKey.tab, shift: true);
      await page.settle();
      await page.type('1.001');
      await page.key(LogicalKeyboardKey.tab);
      await page.key(LogicalKeyboardKey.enter);
      expect(page.rowEnds.single.values, isEmpty);
      expect(page.valueAt(2), 1);
    });

    testWidgets('and stores the column itself from then on', (tester) async {
      final page = await open(
        tester,
        checkboxColumn,
        stored: false,
        answer: (page, event) {
          if (event is MzCellEditEnd) {
            page.rows[2]['${event.columnId}'] = event.value;
          }
        },
      );
      await page.key(LogicalKeyboardKey.space);
      await page.key(LogicalKeyboardKey.tab);
      page.rows[2]['x'] = false;
      await page.rebuild();
      await page.key(LogicalKeyboardKey.tab, shift: true);
      expect(page.draft.value, isFalse);
      await page.key(LogicalKeyboardKey.enter);
      expect(page.rowEnds.single.values, isEmpty);
    });

    testWidgets('of a checkbox toggled without opening it', (tester) async {
      final page = await open(
        tester,
        checkboxColumn,
        stored: false,
        answer: (page, event) {
          if (event is MzCellEditEnd && event.columnId == 'x') {
            page.rows[2]['x'] = null;
          }
        },
      );
      await page.reset();
      await page.tap(2, 'p');
      await page.key(LogicalKeyboardKey.arrowRight);
      await page.key(LogicalKeyboardKey.space);
      expect(page.draft.cell, isNull);
      expect(page.ends.single.value, isTrue);
      expect(page.rowEnds.single.values, isEmpty);
      expect(page.valueAt(2), isNull);
    });
  });

  group('the row holds what the user made of a cell', () {
    for (final MapEntry(key: name, value: kind) in _kinds.entries) {
      // A text is told as its editor is left.
      for (final leaves in [if (name != 'a text') false, true]) {
        final how = '$name${leaves ? ' left by Tab' : ''}';

        testWidgets('when the stored value changes later: $how', (
          tester,
        ) async {
          final page = await open(tester, kind.column, stored: kind.stored);
          await kind.first(page);
          if (leaves) await page.key(LogicalKeyboardKey.tab);
          for (final theirs in [kind.two, kind.stored, kind.two]) {
            page.rows[2]['x'] = theirs;
            await page.rebuild();
          }
          if (!leaves) expect(page.draft.value, kind.one);
          await page.key(LogicalKeyboardKey.enter);
          expect(page.rowEnds.single.values, {'x': kind.one});
          expect(page.valueAt(2), kind.one);
        });

        for (final before in [false, true]) {
          testWidgets('${before ? 'not over one staged before' : 'as it is'} '
              'until the app stages it late: $how', (tester) async {
            final page = await open(tester, kind.column, stored: kind.stored);
            Future<void> stage(Object? value) {
              page.pending = {
                2: {'x': value},
              };
              return page.rebuild();
            }

            if (before) {
              await page.key(LogicalKeyboardKey.tab);
              await stage(kind.one);
              await page.key(LogicalKeyboardKey.tab, shift: true);
              await page.settle();
            }
            await (before ? kind.second : kind.first)(page);
            final made = before ? kind.two : kind.one;
            if (leaves) await page.key(LogicalKeyboardKey.tab);
            await page.settle();
            // What the open cell or the one left holds.
            Object? held() => leaves
                ? (page.draft.reported.value['x']?.value ?? (page.heldAt(2),))
                      .$1
                : page.draft.value;
            for (var build = 0; build < 3; build++) {
              await page.rebuild();
              expect(held(), kind.one);
            }
            await stage(made);
            expect(page.draft.reported.value, isEmpty);
            expect(held(), made);
            await page.key(LogicalKeyboardKey.enter);
            expect(
              page.rowEnds.single.values,
              made == kind.stored ? isEmpty : {'x': made},
            );
          });
        }
      }
    }

    testWidgets('when the column makes an object at each read', (tester) async {
      final page = await open(
        tester,
        (read) => MzColumn(
          id: 'x',
          title: 'X',
          width: const MzColumnWidth.fixed(150),
          value: (r) => ['${read(r)}'],
          format: (value) => (value! as List<String>).single,
          parse: (text) => [text],
          editor: textEditor,
        ),
        stored: 'a',
      );
      await page.type('b');
      await page.key(LogicalKeyboardKey.tab);
      await page.rebuild();
      await page.key(LogicalKeyboardKey.enter);
      expect(page.rowEnds.single.values, {
        'x': ['b'],
      });
    });

    testWidgets('when its column left the table', (tester) async {
      final page = await open(tester, checkboxColumn, stored: false);
      await page.key(LogicalKeyboardKey.space);
      await page.key(LogicalKeyboardKey.tab);
      await page.removeColumn();
      await page.key(LogicalKeyboardKey.enter);
      expect(page.rowEnds.single.values, {'x': true});
    });
  });

  group('what the app staged wins', () {
    /// The app, as it stages [value] whatever it is told.
    void Function(EditPage, MzCellEditEvent) stages(
      Object? value, {
      required bool inPlace,
    }) => (page, event) {
      if (event is! MzCellEditEnd || event.columnId != 'x') return;
      if (inPlace) {
        (page.pending[event.rowKey!] ??= {})['x'] = value;
      } else {
        page.pending = {
          event.rowKey!: {'x': value},
        };
      }
    };

    for (final MapEntry(key: name, value: kind) in _kinds.entries) {
      for (final inPlace in [true, false]) {
        testWidgets('when that is the value it stores: $name '
            '(${inPlace ? 'in place' : 'new map'})', (tester) async {
          final page = await open(
            tester,
            kind.column,
            stored: kind.stored,
            answer: stages(kind.stored, inPlace: inPlace),
          );
          await kind.first(page);
          await page.key(LogicalKeyboardKey.tab);
          await page.key(LogicalKeyboardKey.tab, shift: true);
          await page.settle();
          expect(page.draft.value, kind.stored);
          expect(page.draft.initialValue, kind.stored);
          await page.key(LogicalKeyboardKey.enter);
          expect(page.rowEnds.single.values, isEmpty);
          expect(page.valueAt(2), kind.stored);
        });
      }
    }

    testWidgets('in the open editor, which goes on from it', (tester) async {
      for (final stored in [false, true]) {
        final page = await open(
          tester,
          checkboxColumn,
          stored: stored,
          answer: stages(stored, inPlace: false),
        );
        await page.key(LogicalKeyboardKey.space);
        await page.settle();
        expect(page.draft.value, stored);
        final box = tester.widget<Semantics>(
          find
              .descendant(
                of: find.byType(MzCellCheckboxEditor),
                matching: find.byWidgetPredicate(
                  (w) => w is Semantics && w.properties.checked != null,
                ),
              )
              .first,
        );
        expect(box.properties.checked, stored);
        await page.key(LogicalKeyboardKey.space);
        expect(page.ends.last.oldValue, stored);
        expect(page.ends.last.value, !stored);
      }
    });

    for (final MapEntry(key: name, value: kind) in _kinds.entries) {
      // A text is told as its editor is left.
      for (final leaves in [if (name != 'a text') false, true]) {
        testWidgets('until it stages nothing: the stored value is back in '
            '$name${leaves ? ' left by Tab' : ''}', (tester) async {
          final page = await open(
            tester,
            kind.column,
            stored: kind.stored,
            staging: Staging.newMap,
          );
          await kind.first(page);
          if (leaves) await page.key(LogicalKeyboardKey.tab);
          await page.settle();
          expect(page.pending[2]!['x'], kind.one);
          page.pending = {};
          await page.rebuild();
          if (leaves) await page.key(LogicalKeyboardKey.tab, shift: true);
          await page.settle();
          expect(page.draft.value, kind.stored);
          await page.key(LogicalKeyboardKey.enter);
          expect(page.rowEnds.single.values, isEmpty);
        });
      }
    }

    testWidgets('not over a text the user typed since', (tester) async {
      final page = await open(
        tester,
        _host,
        stored: 1,
        answer: stages(5, inPlace: false),
      );
      _hosted.commit(2);
      await page.settle();
      expect(page.draft.text?.text, '5');
      _hosted.commit(3);
      page.draft.text!.text = '34';
      await page.settle();
      expect(page.draft.text?.text, '34');
    });
  });

  group('after a value its editor committed itself, an edit', () {
    testWidgets('goes on by Tab, though it began by typing', (tester) async {
      final page = await open(tester, _host, stored: 1);
      await page.reset();
      await page.typeOnto(2);
      expect(page.draft.entering, isTrue);
      _hosted.commit(2);
      await page.settle();
      expect(page.draft.entering, isFalse);
      expect(page.draft.text?.text, '2');
      page.events.clear();
      await page.key(LogicalKeyboardKey.tab);
      expect(page.draft.cell?.column, 'z');
      expect(page.rowEnds, isEmpty);
      await page.key(LogicalKeyboardKey.enter);
      expect(page.rowEnds.single.values, {'x': 2});
    });

    testWidgets('shows all options, though it began by typing one', (
      tester,
    ) async {
      final page = await open(tester, _options, stored: 'open');
      await page.reset();
      await page.tap(2, 'x');
      await tester.sendKeyEvent(LogicalKeyboardKey.keyH, character: 'h');
      await page.settle();
      expect(page.picking, isTrue);
      expect(find.text('closed'), findsNothing);
      await tester.tap(find.text('held').last);
      await page.settle();
      expect(page.ends.last.value, 'held');
      await page.key(LogicalKeyboardKey.space);
      await page.settle();
      expect(page.picking, isTrue);
      expect(find.text('closed'), findsOneWidget);
    });

    testWidgets('is still changed from what it started from', (tester) async {
      for (final kind in _kinds.values) {
        final page = await open(tester, kind.column, stored: kind.stored);
        expect(page.draft.changed, isFalse);
        await kind.first(page);
        await page.settle();
        expect(page.draft.changed, isTrue);
        expect(page.draft.initialValue, kind.stored);
      }
    });

    testWidgets('ends with it when the app ends the edit as it hears of it', (
      tester,
    ) async {
      final page = await open(
        tester,
        checkboxColumn,
        stored: false,
        answer: (page, event) {
          if (event is MzCellEditEnd && event.reason == .tap) {
            page.controller.endEdit();
          }
        },
      );
      await page.key(LogicalKeyboardKey.space);
      expect(page.draft.cell, isNull);
      expect(page.rowEnds.single.values, {'x': true});
      expect(page.valueAt(2), isTrue);
    });
  });
}

late MzCellEditorController _hosted;

/// A column whose editor is the app's own field, which can commit a value.
MzColumn _host(Object? Function(int) read) => MzColumn(
  id: 'x',
  title: 'X',
  width: const MzColumnWidth.fixed(150),
  text: (r) => '${read(r)}',
  editor: (context, cell, draft) => MzCellEditorHost(
    cell: cell,
    draft: draft,
    builder: (context, controller) {
      _hosted = controller;
      return TextField(
        controller: controller.textController,
        focusNode: controller.focusNode,
      );
    },
  ),
);
