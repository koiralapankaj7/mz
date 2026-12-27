// A table in another one: in the detail area of a row, or in a cell. Each key
// is the table's that the user is in: it does there what it does in a table
// alone, and the table around hears nothing of it.

import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import '../support/edit_harness.dart' show textEditor;
import '../support/fuzz_seeds.dart';
import '../support/keys_harness.dart' show KeysClip;

enum _Place { alone, detail, cell }

/// What a table is told by its user.
class _Log {
  final said = <String>[];

  /// What fails in the app.
  String? failsOn;

  void call(Object what) {
    if (what == failsOn) throw StateError('$what');
    said.add('$what');
  }
}

/// A table with the keys of a sheet, and with those of every other feature when
/// it has [all] of them.
Widget _table({
  required MzTableController controller,
  required _Log log,
  required bool all,
  Widget? detail,
  Widget? inCell,
  Map<Type, Action<Intent>>? actions,
  MzEditTrigger trigger = MzEditTrigger.focusedTap,
  FocusNode? focusNode,
}) => MzTable.builder(
  controller: controller,
  focusNode: focusNode,
  primary: false,
  rowCount: 12,
  rowKey: (r) => r,
  itemExtent: detail == null && inCell == null ? 30 : null,
  itemExtentBuilder: inCell == null ? null : (r) => r == 1 ? 260 : 30,
  columns: [
    for (final id in ['a', 'b', 'c'])
      MzColumn(
        id: id,
        title: id,
        width: const MzColumnWidth.fixed(110),
        text: (r) => '$id$r',
        editor: id == 'c' ? null : textEditor,
      ),
    if (inCell != null)
      MzColumn(
        id: 'table',
        title: 'table',
        width: const MzColumnWidth.fixed(420),
        text: (r) => '',
        cellBuilder: (_, cell) => cell.row == 1 ? inCell : const SizedBox(),
      ),
  ],
  rowDetails: detail == null
      ? null
      : MzRowDetails(
          expanded: const {1},
          builder: (_, _) => SizedBox(height: 260, child: detail),
        ),
  navigation: MzTableNavigation.cells(
    actions: actions,
    onCursorChanged: (change) => log('cursor $change'),
    onCellActivate: (event) => log('activates $event'),
  ),
  editing: MzTableEditing(
    trigger: trigger,
    onEdit: (event) => log(switch (event) {
      MzCellEditStart() => 'starts ${event.rowId} ${event.columnId}',
      MzCellEditEnd() =>
        'ends ${event.rowId} ${event.columnId} ${event.reason.name} '
            '${event.value} cancelled: ${event.cancelled}',
      _ => '${event.runtimeType}',
    }),
    onUndo: all ? (_) => log('undo') : null,
    onRedo: all ? (_) => log('redo') : null,
    onFill: all ? (fill) => log('fills') : null,
  ),
  selection: all
      ? MzTableSelection.cells(
          columns: true,
          onRangeChanged: (change) => log('range'),
        )
      : null,
  clipboard: all
      ? MzTableClipboard(
          onPaste: (paste) => log('pastes'),
          onCut: (cut) => log('cuts'),
          onClear: (clear) => log('clears'),
        )
      : null,
  sorting: all
      ? MzTableSorting(sortKeys: const [], onSort: (_) => log('sorts'))
      : null,
  columnResizing: all
      ? MzColumnResizing(onResize: (event) => log('resizes'))
      : null,
  columnReordering: all
      ? MzColumnReordering(onReorder: (event) => log('moves a column'))
      : null,
  rowReordering: all
      ? MzRowReordering(
          onReorder: (event) {
            // Alt and an arrow in any control of a row move that row.
            final itsOwn = event is MzRowReorderEnd && event.from == 1;
            if (!itsOwn) log('moves $event');
          },
        )
      : null,
);

class _Page {
  _Page(this.tester);

  final WidgetTester tester;
  final _innerFocus = FocusNode();
  final outer = MzTableController();
  MzTableController inner = MzTableController();
  final outerLog = _Log();
  _Log innerLog = _Log();
  final clip = KeysClip();

  void dispose() {
    outer.dispose();
    inner.dispose();
    _innerFocus.dispose();
  }

  Future<void> show(
    _Place place, {
    bool all = true,
    Map<Type, Action<Intent>>? outerActions,
    Map<Type, Action<Intent>> around = const {},
    Map<Type, Action<Intent>> between = const {},
    MzEditTrigger trigger = MzEditTrigger.focusedTap,
    FocusNode? outerFocus,
  }) async {
    tester.view
      ..physicalSize = const Size(1000, 700)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    clip.install(tester);
    clip.text = 'x\ty';
    await tester.pumpWidget(const SizedBox());
    inner.dispose();
    inner = MzTableController();
    innerLog = _Log();
    outerLog.said.clear();
    outer.cursor.value = null;
    final table = Actions(
      actions: between,
      child: _table(
        controller: inner,
        focusNode: _innerFocus,
        log: innerLog,
        all: all,
        trigger: trigger,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Actions(
            actions: around,
            child: place == _Place.alone
                ? Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(width: 420, height: 260, child: table),
                  )
                : _table(
                    controller: outer,
                    focusNode: outerFocus,
                    trigger: trigger,
                    log: outerLog,
                    all: true,
                    actions: outerActions,
                    detail: place == _Place.detail ? table : null,
                    inCell: place == _Place.cell ? table : null,
                  ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Offset at(MzTableController table, int row, Object column) =>
      // Only used to aim.
      table.client!.cellRect(row, column)!.center;

  /// Puts the cursor of the table around on another row, when there is one.
  void leaveCursorOutside() {
    // Only to know that it is there.
    if (outer.client == null) return;
    outer.cursor.value = const MzCellPosition(row: 0, rowKey: 0, column: 'b');
    outerLog.said.clear();
  }

  Future<void> press(MzTableController table, int row, Object column) async {
    await tester.tapAt(at(table, row, column));
    await tester.pumpAndSettle();
  }

  Future<void> send(SingleActivator keys) async {
    final held = [
      if (keys.control) LogicalKeyboardKey.controlLeft,
      if (keys.shift) LogicalKeyboardKey.shiftLeft,
      if (keys.alt) LogicalKeyboardKey.altLeft,
      if (keys.meta) LogicalKeyboardKey.metaLeft,
    ];
    for (final key in held) {
      await tester.sendKeyDownEvent(key);
    }
    await tester.sendKeyEvent(keys.trigger);
    for (final key in held.reversed) {
      await tester.sendKeyUpEvent(key);
    }
    await tester.pumpAndSettle();
  }

  Future<void> focusInner() async {
    if (_innerFocus.hasFocus || inner.draft.cell != null) return;
    _innerFocus.requestFocus();
    await tester.pumpAndSettle();
  }

  /// All that the user sees and the app hears of the inner table.
  String get state => [
    ...innerLog.said,
    'cursor ${inner.cursor.value}',
    'ranges ${inner.range.ranges}',
    'draft of ${inner.draft.cell}: ${inner.draft.text?.text}',
    'clip ${clip.text}',
  ].join('\n');
}

String _name(SingleActivator keys) => [
  if (keys.control) 'Control',
  if (keys.alt) 'Alt',
  if (keys.shift) 'Shift',
  keys.trigger.keyLabel,
].join('+');

/// The keys that lead out of a table which has no use for them.
final Set<LogicalKeyboardKey> _leaving = {
  LogicalKeyboardKey.tab,
  LogicalKeyboardKey.escape,
};

/// Where the user is as the key comes.
final _before = <String, Future<void> Function(_Page page)>{
  'on a cell': (page) => page.press(page.inner, 2, 'a'),
  'in an open editor': (page) async {
    await page.press(page.inner, 2, 'a');
    await page.send(const SingleActivator(LogicalKeyboardKey.f2));
    await page.tester.enterText(find.byType(EditableText), 'typed');
    await page.tester.pump();
  },
  'on a header': (page) async {
    await page.press(page.inner, 0, 'b');
    await page.send(const SingleActivator(LogicalKeyboardKey.arrowUp));
  },
};

/// One key for each thing that the keys of a table do.
final List<SingleActivator> _keys = [
  ...{
    for (final MapEntry(key: keys, value: intent)
        in MzTable.defaultShortcutsFor(TargetPlatform.linux).entries)
      intent: keys as SingleActivator,
  }.values,
  const SingleActivator(LogicalKeyboardKey.space, control: true),
  const SingleActivator(LogicalKeyboardKey.keyQ),
];

void main() {
  late _Page page;

  void open(WidgetTester tester) {
    page = _Page(tester);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      page.dispose();
    });
  }

  for (final all in [true, false]) {
    for (final MapEntry(key: where, value: before) in _before.entries) {
      testWidgets(
        'each key $where of a table in another one does what it does in a '
        'table alone (${all ? 'every feature' : 'cells and editing'})',
        (tester) async {
          open(tester);
          final wrong = <String>[];
          for (final keys in _keys) {
            await page.show(_Place.alone, all: all);
            await before(page);
            final idle = page.state;
            await page.send(keys);
            final alone = page.state;
            for (final place in [_Place.detail, _Place.cell]) {
              await page.show(place, all: all);
              page.leaveCursorOutside();
              await before(page);
              await page.send(keys);
              final where = '${_name(keys)} in a ${place.name}';
              if (page.state != alone) {
                wrong.add('$where:\n${page.state}\nalone:\n$alone');
              }
              final leaves = alone == idle && _leaving.contains(keys.trigger);
              if (page.outerLog.said.isNotEmpty && !leaves) {
                wrong.add('$where: the table around ${page.outerLog.said}');
              }
            }
          }
          expect(wrong, isEmpty, reason: wrong.join('\n\n'));
        },
        variant: TargetPlatformVariant.only(TargetPlatform.linux),
      );
    }
  }

  for (final seed in fuzzSeeds(8)) {
    testWidgets('random keys and presses in a table in another one do what '
        'they do in a table alone (seed $seed)', (tester) async {
      open(tester);
      final random = Random(seed);
      final steps = [
        for (var i = 0; i < 25; i++)
          if (random.nextInt(4) == 0)
            (random.nextInt(5), 'abc'[random.nextInt(3)])
          else
            _keys[random.nextInt(_keys.length)],
      ];
      final place = _Place.values[1 + seed % 2];
      Future<List<String>> run(_Place place) async {
        await page.show(place, all: seed % 4 < 2);
        page.leaveCursorOutside();
        await page.press(page.inner, 1, 'a');
        final states = <String>[];
        for (final step in steps) {
          switch (step) {
            case (final int row, final String column):
              unawaited(page.inner.revealCell(row, column));
              await tester.pumpAndSettle();
              await page.press(page.inner, row, column);
            case final SingleActivator keys:
              await page.send(keys);
          }
          states.add('$step ${page.state}');
          // Where a table alone gives the focus away, the one around takes it.
          await page.focusInner();
        }
        return states;
      }

      final alone = await run(_Place.alone);
      expect(await run(place), alone, reason: 'seed $seed, ${place.name}');
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
  }

  for (final place in [_Place.detail, _Place.cell]) {
    testWidgets('a press on a cell of one table ends the edit in the other '
        '(in a ${place.name})', (tester) async {
      open(tester);
      await page.show(place, trigger: MzEditTrigger.tap);
      bool isEdit(String said) =>
          said.startsWith('starts') || said.startsWith('ends');
      Iterable<String> heard(_Log log) => log.said.where(isEdit);

      await page.press(page.outer, 0, 'a');
      expect(heard(page.outerLog), ['starts 0 a']);
      await page.press(page.inner, 2, 'b');
      expect(heard(page.outerLog), [
        'starts 0 a',
        'ends 0 a tap a0 cancelled: false',
      ]);
      expect(heard(page.innerLog), ['starts 2 b']);
      await page.press(page.outer, 0, 'b');
      expect(heard(page.innerLog), [
        'starts 2 b',
        'ends 2 b focusLeft b2 cancelled: false',
      ]);
      expect(heard(page.outerLog).last, 'starts 0 b');
      expect(find.byType(MzCellTextEditor), findsOneWidget);
    });

    testWidgets('Escape with nothing to cancel goes back to the table around '
        '(from a ${place.name})', (tester) async {
      open(tester);
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await page.show(place, outerFocus: focus);
      page.outer.cursor.value = MzCellPosition(
        row: 1,
        rowKey: 1,
        column: place == _Place.cell ? 'table' : 'b',
      );
      await page.press(page.inner, 2, 'a');
      expect(focus.hasPrimaryFocus, isFalse);
      await page.send(const SingleActivator(LogicalKeyboardKey.escape));
      expect(focus.hasPrimaryFocus, isTrue);
      expect(page.outer.cursor.value?.row, 1);
    });
  }

  testWidgets('a table in a cell keeps its scroll as an edit in it ends', (
    tester,
  ) async {
    open(tester);
    await page.show(_Place.cell);
    final table = find.byWidgetPredicate(
      (w) => w is MzTable && w.controller == page.inner,
    );
    final position = tester
        .state<ScrollableState>(
          find.descendant(of: table, matching: find.byType(Scrollable)).first,
        )
        .position;
    await page.press(page.inner, 3, 'a');
    await page.send(const SingleActivator(LogicalKeyboardKey.f2));
    position.jumpTo(40);
    await tester.pump();
    await page.press(page.inner, 4, 'b');
    expect(page.inner.draft.cell, isNull);
    expect(position.pixels, 40);
  });

  testWidgets(
    'the actions an app gives a table are not those of a table in it',
    (tester) async {
      open(tester);
      final heard = <String>[];
      CallbackAction<MzActivateIntent> says(String what) =>
          CallbackAction(onInvoke: (_) => heard.add(what));

      await page.show(
        _Place.detail,
        outerActions: {MzActivateIntent: says('outer')},
      );
      await page.press(page.inner, 2, 'c');
      await page.send(const SingleActivator(LogicalKeyboardKey.enter));
      expect(heard, isEmpty);
      expect(page.innerLog.said.last, startsWith('activates'));
      await page.press(page.outer, 0, 'c');
      await page.send(const SingleActivator(LogicalKeyboardKey.enter));
      expect(heard, ['outer']);

      heard.clear();
      await page.show(
        _Place.detail,
        between: {MzActivateIntent: says('between')},
      );
      await page.press(page.inner, 2, 'c');
      await page.send(const SingleActivator(LogicalKeyboardKey.enter));
      expect(heard, ['between']);
      await page.press(page.outer, 0, 'c');
      await page.send(const SingleActivator(LogicalKeyboardKey.enter));
      expect(heard, ['between']);
      expect(page.outerLog.said.last, startsWith('activates'));
    },
  );

  testWidgets('an error of the app in a table leaves the keys of the table '
      'around as they were', (tester) async {
    open(tester);
    const delete = SingleActivator(LogicalKeyboardKey.delete);
    for (final place in [_Place.detail, _Place.cell]) {
      await page.show(place);
      page.leaveCursorOutside();
      await page.press(page.inner, 2, 'a');
      page.innerLog.failsOn = 'clears';
      await page.send(delete);
      expect(tester.takeException(), isStateError);

      page.innerLog
        ..failsOn = null
        ..said.clear();
      await page.press(page.outer, 0, 'a');
      page.outerLog.said.clear();
      await page.send(delete);
      expect(page.outerLog.said, ['clears'], reason: '$place');
      expect(page.innerLog.said, isEmpty, reason: '$place');

      await page.press(page.inner, 3, 'a');
      page.innerLog.said.clear();
      await page.send(delete);
      expect(page.innerLog.said, ['clears'], reason: '$place');
    }
  });

  testWidgets('Escape in a table in the menu of a cell closes that menu', (
    tester,
  ) async {
    open(tester);
    final focus = FocusNode();
    addTearDown(focus.dispose);
    final menu = _Menu();
    await page.show(
      _Place.cell,
      outerFocus: focus,
      between: {DismissIntent: menu},
    );
    page.outer.cursor.value = const MzCellPosition(
      row: 1,
      rowKey: 1,
      column: 'table',
    );
    await page.press(page.inner, 2, 'a');
    const escape = SingleActivator(LogicalKeyboardKey.escape);
    await page.send(escape);
    expect((menu.isOpen, focus.hasPrimaryFocus), (false, false));
    await page.send(escape);
    expect(focus.hasPrimaryFocus, isTrue);
  });

  testWidgets('an action above both tables overrides the one of the table the '
      'user is in', (tester) async {
    open(tester);
    final above = _Asks();
    await page.show(_Place.detail, around: {MzActivateIntent: above});
    for (final (table, log) in [
      (page.inner, page.innerLog),
      (page.outer, page.outerLog),
    ]) {
      await page.press(table, 0, 'c');
      final before = log.said.length;
      await page.send(const SingleActivator(LogicalKeyboardKey.enter));
      expect(log.said, hasLength(before));
      expect(above.asked, 1);
      above.passesOn = true;
      await page.send(const SingleActivator(LogicalKeyboardKey.enter));
      expect(log.said, hasLength(before + 1));
      expect(log.said.last, startsWith('activates'));
      above
        ..asked = 0
        ..passesOn = false;
    }
  });
}

/// Closes the menu around a table.
class _Menu extends DismissAction {
  bool isOpen = true;

  @override
  bool isEnabled(DismissIntent intent) => isOpen;

  @override
  void invoke(DismissIntent intent) => isOpen = false;
}

/// An app's own Enter, which [passesOn] the key to the table when it says so.
class _Asks extends Action<MzActivateIntent> {
  int asked = 0;
  bool passesOn = false;

  @override
  Object? invoke(MzActivateIntent intent) {
    asked++;
    return passesOn ? callingAction?.invoke(intent) : null;
  }
}
