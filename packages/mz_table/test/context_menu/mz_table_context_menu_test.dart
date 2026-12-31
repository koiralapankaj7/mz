// The context menu (context_menu/mz_table_context_menu.dart): its details,
// and MzTableContextMenu, the table's own sectioned menu in the widgets
// layer (Copy, the row's swipe actions, then the app's sections, in a
// panel of the table's colours at the anchor). Ported from
// test/legacy/context_menu/mz_table_context_menu_test.dart: the custom
// entries, at the pointer and moved in to fit, an outside tap, Escape and
// a chosen entry closing it with the focus back on the table, Tab kept
// inside, Shift+F10 offering the swipe actions, a right click on the row
// being edited, and the clipboard's Copy.
// Opening the menu itself (the menu key at the focused cell, a right
// click, a long press, onRowSecondaryTap) is in
// navigation/mz_table_keys_test; the Material popup form (its widths,
// route semantics and animation) in
// material/mz_table_material_context_menu_test.

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/columns/mz_column_menu.dart' show MzPlainMenuPanel;
import 'package:mz_table/src/rendering/render_mz_table_row.dart'
    show MzTableRowRole;

import '../support/edit_harness.dart';
import '../support/table_harness.dart';

final List<MzColumn> _columns = [
  for (var c = 0; c < 3; c++)
    MzColumn(
      id: 'c$c',
      title: 'C$c',
      width: const MzColumnWidth.fixed(100),
      text: (r) => 'r$r c$c',
    ),
];

/// What a table pumped by [_pump] recorded.
class _Log {
  final menus = <MzTableContextMenuDetails>[];
  final opened = <int>[];
  final taps = <int>[];
  final swiped = <String>[];
}

Future<_Log> _pump(
  WidgetTester tester, {
  int rows = 10,
  bool swiping = false,
  bool clipboard = false,
  List<List<ContextMenuButtonItem>> Function(MzTableContextMenuDetails)?
  sections,
  Size size = const Size(600, 400),
}) async {
  final log = _Log();
  await pumpTable(
    tester,
    MzTable.builder(
      rowCount: rows,
      columns: _columns,
      itemExtent: 30,
      navigation: const MzTableNavigation.cells(),
      clipboard: clipboard ? const MzTableClipboard() : null,
      gestures: MzTableGestures(
        onRowTap: (tap) {
          log.taps.add(tap.index);
          return .forwarded;
        },
      ),
      rowSwiping: swiping
          ? MzRowSwiping(
              start: [
                MzSwipeAction(
                  label: 'Flag',
                  onPressed: (i) => log.swiped.add('flag $i'),
                ),
              ],
              end: [
                MzSwipeAction(
                  label: 'Delete',
                  onPressed: (i) => log.swiped.add('delete $i'),
                ),
              ],
              canSwipe: (i) => i != 3,
            )
          : null,
      contextMenuBuilder: (context, details) {
        log.menus.add(details);
        return MzTableContextMenu(
          details: details,
          sections:
              sections?.call(details) ??
              [
                [
                  ContextMenuButtonItem(
                    label: 'Open',
                    onPressed: () => log.opened.add(details.index),
                  ),
                  ContextMenuButtonItem(label: 'Log', onPressed: () {}),
                ],
              ],
        );
      },
    ),
    size: size,
  );
  return log;
}

/// The middle of cell [column] of row [row].
Offset _cell(WidgetTester tester, int row, int column) {
  final at = rowsOf(
    tester,
    role: MzTableRowRole.data,
  ).firstWhere((r) => r.index == row);
  return at.localToGlobal(Offset(50 + 100.0 * column, at.size.height / 2));
}

Future<void> _click(
  WidgetTester tester,
  Offset at, {
  int buttons = kPrimaryButton,
}) async {
  await tester.tapAt(at, buttons: buttons, kind: PointerDeviceKind.mouse);
  await tester.pumpAndSettle();
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Future<void> _shiftF10(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.f10);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pumpAndSettle();
}

/// The menu's panel.
Finder _panel() => find.byType(MzPlainMenuPanel);

/// The lines between the panel's groups.
Finder _dividers() => find.descendant(
  of: _panel(),
  matching: find.byWidgetPredicate((w) => w is SizedBox && w.height == 1),
);

void main() {
  test('details name the row, the cell and the anchor', () {
    final details = MzTableContextMenuDetails(
      anchor: const Offset(10, 20),
      index: 3,
      rowKey: 'k3',
      cell: const MzTableVicinity(row: 3, column: 'b'),
      hide: () {},
    );
    expect(details.copy, isNull);
    expect(
      details.toString(),
      'MzTableContextMenuDetails(3, b, Offset(10.0, 20.0))',
    );
  });

  testWidgets('right-click opens the custom entries', (tester) async {
    final log = await _pump(tester);
    await _click(tester, _cell(tester, 2, 1), buttons: kSecondaryButton);
    expect(find.text('Open'), findsOneWidget);
    expect(find.text('Log'), findsOneWidget);
    // No clipboard and no swipe actions: the app's group alone.
    expect(find.text('Copy'), findsNothing);
    expect(_dividers(), findsNothing);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(log.opened, [2]);
    expect(find.text('Open'), findsNothing, reason: 'the entry closed it');
  });

  group('right-click', () {
    testWidgets('opens at the pointer', (tester) async {
      await _pump(tester);
      final at = _cell(tester, 2, 1);
      await _click(tester, at, buttons: kSecondaryButton);
      expect(
        tester.getTopLeft(_panel()),
        offsetMoreOrLessEquals(at, epsilon: 0.5),
      );
    });

    testWidgets('near the edges it moves in and stays inside the overlay', (
      tester,
    ) async {
      await _pump(tester, rows: 40, size: const Size(330, 400));
      // The last cell of the last row in view, near the right and bottom.
      final rows = rowsOf(tester, role: MzTableRowRole.data);
      final last = rows.lastWhere(
        (r) => r.localToGlobal(Offset(0, r.size.height)).dy <= 400,
      );
      final at = _cell(tester, last.index, 2) + const Offset(20, 0);
      await _click(tester, at, buttons: kSecondaryButton);
      final rect = tester.getRect(_panel());
      expect(rect.right, lessThanOrEqualTo(330));
      expect(rect.bottom, lessThanOrEqualTo(400));
      expect(rect.left, lessThan(at.dx), reason: 'moved to the left');
      expect(rect.top, lessThan(at.dy), reason: 'moved up');
    });

    testWidgets('an outside tap closes it and does not reach the table', (
      tester,
    ) async {
      final log = await _pump(tester);
      await _click(tester, _cell(tester, 4, 1), buttons: kSecondaryButton);
      expect(find.text('Open'), findsOneWidget);
      // Row 1, above the menu.
      await _click(tester, _cell(tester, 1, 0));
      expect(find.text('Open'), findsNothing);
      expect(log.taps, isEmpty);
    });

    testWidgets('Escape closes it and the focus goes back to the table', (
      tester,
    ) async {
      await _pump(tester);
      await _click(tester, _cell(tester, 2, 1));
      final before = FocusManager.instance.primaryFocus;
      await _click(tester, _cell(tester, 2, 1), buttons: kSecondaryButton);
      expect(FocusManager.instance.primaryFocus, isNot(before));
      await _press(tester, LogicalKeyboardKey.escape);
      expect(find.text('Open'), findsNothing);
      expect(FocusManager.instance.primaryFocus, same(before));
    });

    testWidgets('choosing an entry closes it, gives the focus back and runs '
        'it', (tester) async {
      final log = await _pump(tester);
      await _click(tester, _cell(tester, 2, 1));
      final before = FocusManager.instance.primaryFocus;
      await _click(tester, _cell(tester, 2, 1), buttons: kSecondaryButton);
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Open'), findsNothing);
      expect(log.opened, [2]);
      expect(FocusManager.instance.primaryFocus, same(before));
    });

    for (final key in [
      LogicalKeyboardKey.tab,
      LogicalKeyboardKey.arrowDown,
    ]) {
      testWidgets('${key.keyLabel} goes to an entry of a menu of the '
          "app's own", (tester) async {
        final chosen = <String>[];
        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: 10,
            columns: _columns,
            itemExtent: 30,
            navigation: const MzTableNavigation.cells(),
            contextMenuBuilder: (context, details) => Column(
              children: [
                for (final entry in ['Open', 'Log'])
                  FocusableActionDetector(
                    actions: {
                      ActivateIntent: CallbackAction<ActivateIntent>(
                        onInvoke: (_) {
                          chosen.add('$entry ${details.index}');
                          details.hide();
                          return null;
                        },
                      ),
                    },
                    child: Text(entry),
                  ),
              ],
            ),
          ),
        );
        await _click(tester, _cell(tester, 2, 1));
        final before = FocusManager.instance.primaryFocus;
        await _shiftF10(tester);
        await _press(tester, key);
        await _press(tester, LogicalKeyboardKey.enter);
        expect(chosen, ['Open 2']);
        expect(find.text('Open'), findsNothing);
        expect(FocusManager.instance.primaryFocus, same(before));
      });
    }

    testWidgets('Tab stays inside the menu', (tester) async {
      await _pump(tester);
      await _click(tester, _cell(tester, 2, 1), buttons: kSecondaryButton);
      for (var i = 0; i < 6; i++) {
        await _press(tester, LogicalKeyboardKey.tab);
        final focus = FocusManager.instance.primaryFocus?.context;
        expect(
          focus?.findAncestorWidgetOfExactType<MzPlainMenuPanel>(),
          isNotNull,
          reason: 'Tab $i',
        );
      }
    });

    testWidgets('the first enabled entry has the focus, the arrows move it '
        'and Enter chooses; a disabled entry does nothing', (tester) async {
      final chosen = <String>[];
      await _pump(
        tester,
        sections: (details) => [
          const [ContextMenuButtonItem(label: 'Off', onPressed: null)],
          const [],
          [
            ContextMenuButtonItem(
              label: 'One',
              onPressed: () => chosen.add('one'),
            ),
            ContextMenuButtonItem(
              label: 'Two',
              onPressed: () => chosen.add('two'),
            ),
          ],
        ],
      );
      await _click(tester, _cell(tester, 1, 1), buttons: kSecondaryButton);
      // Two groups: the empty one is left out.
      expect(_dividers(), findsOneWidget);
      // The focus is on One, the first enabled entry.
      // The arrows walk the menu, not the table's one Tab stop.
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _press(tester, LogicalKeyboardKey.enter);
      expect(chosen, ['two']);
      expect(find.text('One'), findsNothing);
      await _click(tester, _cell(tester, 1, 1), buttons: kSecondaryButton);
      await tester.tap(find.text('Off'));
      await tester.pumpAndSettle();
      expect(chosen, ['two']);
      expect(find.text('Off'), findsOneWidget, reason: 'still open');
    });

    testWidgets('no entries show no panel', (tester) async {
      await _pump(tester, sections: (_) => const [[]]);
      await _click(tester, _cell(tester, 1, 1), buttons: kSecondaryButton);
      expect(_panel(), findsNothing);
    });
  });

  group('keyboard', () {
    // Swipe actions are touch only; the row's menu offers them to the
    // keyboard and the mouse.
    testWidgets("Shift+F10 offers the row's swipe actions", (tester) async {
      final log = await _pump(tester, swiping: true);
      await _click(tester, _cell(tester, 2, 0));
      await _shiftF10(tester);
      expect(log.menus.last.index, 2);
      expect(log.menus.last.rowActions.map((a) => a.label), ['Flag', 'Delete']);
      expect(find.text('Flag'), findsOneWidget);
      // The row's actions, then the app's group.
      expect(_dividers(), findsOneWidget);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(log.swiped, ['delete 2']);
      expect(find.text('Open'), findsNothing, reason: 'the entry closed it');
      // A row its canSwipe leaves out has none.
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _shiftF10(tester);
      expect(log.menus.last.index, 3);
      expect(log.menus.last.rowActions, isEmpty);
      expect(find.text('Flag'), findsNothing);
      expect(find.text('Open'), findsOneWidget);
    });

    testWidgets('Shift+F10 opens the menu at the focused cell', (tester) async {
      final log = await _pump(tester);
      await _click(tester, _cell(tester, 2, 1));
      await _shiftF10(tester);
      expect(find.text('Open'), findsOneWidget);
      expect(log.menus.last.index, 2);
      expect(log.menus.last.cell?.column, 'c1');
      expect(
        tester.getTopLeft(_panel()),
        offsetMoreOrLessEquals(log.menus.last.anchor, epsilon: 0.5),
      );
    });
  });

  group('right-click on the row being edited', () {
    for (final sameRow in [true, false]) {
      testWidgets('${sameRow ? 'the same' : 'another'} row: the menu takes '
          'the focus, opens no editor, and one click acts', (tester) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        final chosen = <int>[];
        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: 4,
            rowKey: (row) => row,
            indexOfRowKey: (key) => key as int,
            columns: editColumns,
            itemExtent: editRowHeight,
            controller: controller,
            navigation: const MzTableNavigation.cells(),
            editing: MzTableEditing(onEdit: (_) {}),
            contextMenuBuilder: (context, details) => MzTableContextMenu(
              details: details,
              sections: [
                [
                  ContextMenuButtonItem(
                    label: 'Delete',
                    onPressed: () => chosen.add(details.index),
                  ),
                ],
              ],
            ),
          ),
        );
        controller.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 'a',
          active: true,
        );
        await tester.pumpAndSettle();
        expect(find.byType(EditableText), findsOneWidget);
        final at = sameRow ? 0 : 1;
        // Column b (columns are 120 wide here).
        await _click(tester, _cell(tester, at, 1), buttons: kSecondaryButton);
        expect(find.text('Delete'), findsOneWidget);
        // A right click outside the selection moves the cursor where it
        // lands first (review list 10, as a spreadsheet's): the open edit
        // ends there, as a click elsewhere ends it, and no editor opens.
        expect(controller.cursor.value?.column, 'b');
        expect(controller.cursor.value?.row, at);
        expect(controller.cursor.value?.active, isFalse);
        expect(find.byType(EditableText), findsNothing);
        expect(
          FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<MzPlainMenuPanel>(),
          isNotNull,
          reason: 'the open menu holds the keyboard focus',
        );
        // The menu's keys are its own: typing and the arrows reach no
        // cell under the table's cursor.
        await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(find.byType(EditableText), findsNothing);
        expect(controller.cursor.value?.column, 'b');
        await _click(tester, tester.getCenter(find.text('Delete')));
        expect(find.text('Delete'), findsNothing);
        expect(chosen, [at]);
      });
    }
  });

  // The clipboard's entry: Copy, first, in a group of its own.
  group('clipboard entries', () {
    testWidgets('Copy copies the cell and closes the menu', (tester) async {
      String? clipboard;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboard = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await _pump(tester, clipboard: true, swiping: true);
      await _click(tester, _cell(tester, 2, 1));
      await _click(tester, _cell(tester, 2, 1), buttons: kSecondaryButton);
      // Copy, the row's actions, the app's entries: three groups.
      expect(find.text('Copy'), findsOneWidget);
      expect(_dividers(), findsNWidgets(2));
      expect(
        tester.getTopLeft(find.text('Copy')).dy,
        lessThan(tester.getTopLeft(find.text('Flag')).dy),
      );
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();
      expect(clipboard, 'r2 c1');
      expect(find.text('Copy'), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets("Copy carries the table's strings", (tester) async {
      await pumpTable(
        tester,
        Builder(
          builder: (context) => Localizations.override(
            context: context,
            delegates: const [_StringsDelegate()],
            child: MzTable.builder(
              rowCount: 10,
              columns: _columns,
              itemExtent: 30,
              clipboard: const MzTableClipboard(),
              contextMenuBuilder: (context, details) =>
                  MzTableContextMenu(details: details),
            ),
          ),
        ),
      );
      await _click(tester, _cell(tester, 2, 1), buttons: kSecondaryButton);
      expect(find.text('Kopieren'), findsOneWidget);
      expect(find.text('Copy'), findsNothing);
    });
  });
}

class _Strings extends DefaultMzTableLocalizations {
  const _Strings();

  @override
  String get copy => 'Kopieren';
}

class _StringsDelegate extends LocalizationsDelegate<MzTableLocalizations> {
  const _StringsDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MzTableLocalizations> load(Locale locale) =>
      SynchronousFuture(const _Strings());

  @override
  bool shouldReload(_StringsDelegate old) => false;
}
