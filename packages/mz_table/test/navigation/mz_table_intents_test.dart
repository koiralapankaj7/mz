import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/navigation/mz_table_intents.dart'
    show MzColumnKeyAction;
import 'package:mz_table/src/rendering/render_mz_table_row.dart';

import '../support/edit_harness.dart' show textEditor;
import '../support/selection_harness.dart';
import '../support/table_harness.dart';

const _focusedColor = Color(0xff445566);

class _S1Ping extends Intent {
  const _S1Ping();
}

class _S1DisabledAction extends Action<MzActivateIntent> {
  @override
  bool isEnabled(MzActivateIntent intent) => false;

  @override
  Object? invoke(MzActivateIntent intent) => null;
}

final List<MzColumn> _s2Columns = [
  for (final id in ['a', 'b', 'c'])
    MzColumn(
      id: id,
      width: const MzColumnWidth.fixed(90),
      cellBuilder: (_, cell) => Text('$id${cell.row}'),
    ),
];

MzTableController _s2Controller() {
  final controller = MzTableController();
  addTearDown(controller.dispose);
  return controller;
}

FocusNode _s2Node() {
  final node = FocusNode();
  addTearDown(node.dispose);
  return node;
}

AppRows _s2AppRows() {
  final rows = AppRows();
  addTearDown(rows.dispose);
  return rows;
}

const _s2Style = MzTableThemeData(dataRowHeight: 40);

Widget _s2Host(Widget child) => MaterialApp(
  home: Material(
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 300,
        height: 400,
        child: MzTableTheme.merge(data: _s2Style, child: child),
      ),
    ),
  ),
);

/// Selected rows (the app's) with single cells and columns beside them.
MzTableSelection _s2RowSelection(AppRows rows) => MzTableSelection.rows(
  selected: rows.value,
  onChanged: (change) => rows.take(change.applyTo(rows.value)),
  selectOnTap: null,
  cells: const MzTableSelection.cells(range: false, columns: true),
);

/// A table of 5 rows keyed by index, rebuilt as the app's [rows] change.
Widget _s2Table({
  required MzTableController controller,
  required MzTableNavigation navigation,
  AppRows? rows,
  MzTableSelection? selection,
  MzTableClipboard? clipboard,
  MzTableEditing? editing,
  FocusNode? focusNode,
  List<MzColumnNode>? columns,
}) {
  Widget table(MzSelectedRows? selected) => MzTable.builder(
    rowCount: 5,
    rowKey: (i) => i,
    indexOfRowKey: (key) => key as int,
    controller: controller,
    columns: columns ?? _s2Columns,
    focusNode: focusNode,
    navigation: navigation,
    selection: selection ?? (rows == null ? null : _s2RowSelection(rows)),
    clipboard: clipboard,
    editing: editing,
  );
  return rows == null
      ? table(null)
      : AppRowsBuilder(rows: rows, builder: (_, selected) => table(selected));
}

Future<void> _s2FocusRow(WidgetTester tester, int row) async {
  await tester.tap(find.text('a$row'));
  await tester.pump();
}

Future<void> _s2Press(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool shift = false,
  bool control = false,
}) async {
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  if (control) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pump();
}

int? _s2Row(MzTableController c) => c.cursor.value?.row;

Object? _s2Column(MzTableController c) => c.cursor.value?.column;

class _S2AppIntent extends Intent {
  const _S2AppIntent();
}

class _S2Delegating extends Action<MzMoveIntent> {
  _S2Delegating(this.onCall);

  final VoidCallback onCall;

  @override
  Object? invoke(MzMoveIntent intent) {
    onCall();
    return callingAction?.invoke(intent);
  }
}

/// Runs the built-in copy only when the table would.
class _S2AskBuiltIn extends Action<MzCopyIntent> {
  @override
  bool isEnabled(MzCopyIntent intent) =>
      callingAction?.isEnabled(intent) ?? false;

  @override
  Object? invoke(MzCopyIntent intent) => callingAction?.invoke(intent);
}

void main() {
  group('mz_table_intents_keyboard_test', () {
    late MzTableController controller;
    late AppRows selected;
    final activated = <int>[];
    final columns = <MzColumnNode>[
      MzColumn(
        id: 'a',
        width: const MzColumnWidth.fixed(100),
        text: (row) => 'r$row',
      ),
    ];

    setUp(() {
      activated.clear();
      controller = MzTableController();
      selected = AppRows();
    });
    tearDown(() {
      controller.dispose();
      selected.dispose();
    });

    Future<void> pump(WidgetTester tester) => pumpTable(
      tester,
      AppRowsBuilder(
        rows: selected,
        builder: (context, rows) => MzTable.builder(
          rowCount: 1000,
          rowKey: (i) => i,
          indexOfRowKey: (key) => key as int,
          controller: controller,
          columns: columns,
          // Rows 0..999 at their index: the activated row is the cursor's.
          // The app's own Enter takes the key, so the row keeps its focus.
          navigation: MzTableNavigation.rows(
            actions: {
              MzActivateIntent: CallbackAction<MzActivateIntent>(
                onInvoke: (_) => activated.add(controller.cursor.value!.row),
              ),
            },
          ),
          selection: MzTableSelection.rows(
            selected: rows,
            onChanged: (change) => selected.take(change.applyTo(rows)),
            selectOnTap: null,
          ),
        ),
      ),
      // 240 px viewport, 40 px header and rows: a page is 5 rows.
      size: const Size(300, 240),
      theme: const MzTableThemeData(
        dataRowHeight: 40,
        rowDecoration: WidgetStateMapper({
          WidgetState.focused: MzRowDecoration(color: _focusedColor),
        }),
      ),
    );

    Future<void> key(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pump();
    }

    Future<void> tapRow(WidgetTester tester, int row) async {
      await tester.tapAt(cellRect(tester, dataRow(row), 'a')!.center);
      await tester.pump();
    }

    int? focusRow() => switch (controller.cursor.value) {
      final p? when p.row >= 0 => p.row,
      _ => null,
    };

    testWidgets('tap focuses a row; arrows, page and home/end move it', (
      tester,
    ) async {
      await pump(tester);
      await tapRow(tester, 1);
      expect(focusRow(), 1);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(focusRow(), 2);
      await key(tester, LogicalKeyboardKey.arrowUp);
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(focusRow(), 0);
      // Up from the first row reaches the header (the table is one Tab
      // stop, the arrows go between header and rows), and Down comes back
      // to the first row.
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(controller.cursor.value?.row, lessThan(0));
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(focusRow(), 0);
      await key(tester, LogicalKeyboardKey.pageDown);
      expect(focusRow(), 5);
      await key(tester, LogicalKeyboardKey.end);
      expect(focusRow(), 999);
      expect(columnTexts(tester, 'a'), contains('r999'));
      await key(tester, LogicalKeyboardKey.home);
      expect(focusRow(), 0);
      expect(columnTexts(tester, 'a'), contains('r0'));
    });

    testWidgets('space selects, enter activates, focus decorates', (
      tester,
    ) async {
      await pump(tester);
      await tapRow(tester, 2);
      await key(tester, LogicalKeyboardKey.space);
      expect(selected.value.keys, {2});
      await key(tester, LogicalKeyboardKey.enter);
      expect(activated, [2]);
      RenderBox row(int i) => tester.renderObject<RenderBox>(dataRow(i));
      // The focused look is a layer over the selected one.
      final focusedLayer = paints
        ..something(
          (method, args) =>
              method == #drawRect &&
              (args[1] as Paint).color.toARGB32() == _focusedColor.toARGB32(),
        );
      expect(row(2), focusedLayer);
      expect(row(1), isNot(focusedLayer));
    });

    testWidgets('focus can be set from the controller', (tester) async {
      await pump(tester);
      controller.cursor.focusCell(600, 'a');
      await tester.pump();
      expect(focusRow(), 600);
      expect(dataRow(600), findsNothing);
      unawaited(controller.revealCell(600, 'a'));
      await tester.pumpAndSettle();
      expect(columnTexts(tester, 'a'), contains('r600'));
    });
  });
  group('mz_table_intents_shortcuts_test', () {
    late MzTableController controller;
    final activated = <int>[];
    final columns = [
      MzColumn(
        id: 'a',
        width: const MzColumnWidth.fixed(100),
        text: (i) => 'r$i',
      ),
    ];

    setUp(() {
      activated.clear();
      controller = MzTableController();
    });
    tearDown(() => controller.dispose());

    Future<void> pump(
      WidgetTester tester, {
      Map<ShortcutActivator, Intent>? shortcuts,
      Map<Type, Action<Intent>>? actions,
      Map<Type, Action<Intent>> outer = const {},
    }) => tester.pumpWidget(
      MaterialApp(
        home: Actions(
          actions: outer,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 240,
              child: MzTable.builder(
                rowCount: 50,
                rowKey: (i) => i,
                indexOfRowKey: (key) => key as int,
                itemExtent: 40,
                controller: controller,
                columns: columns,
                // Rows 0..49 at their index: the activated row is its item.
                navigation: MzTableNavigation.rows(
                  shortcuts: shortcuts,
                  actions: actions,
                  onCellActivate: (event) => activated.add(event.row),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    Future<void> focusRow(WidgetTester tester, int row) async {
      final at = rowsOf(
        tester,
        role: MzTableRowRole.data,
      ).firstWhere((r) => r.index == row);
      await tester.tapAt(at.localToGlobal(at.size.center(Offset.zero)));
      await tester.pump();
      expect(controller.cursor.value?.row, row);
    }

    Future<void> key(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pump();
    }

    testWidgets('new bindings run built-in intents', (tester) async {
      await pump(
        tester,
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.keyJ): MzMoveIntent(
            MzTableMove.down,
          ),
          SingleActivator(LogicalKeyboardKey.keyK): MzMoveIntent(
            MzTableMove.up,
          ),
          SingleActivator(LogicalKeyboardKey.keyO): MzActivateIntent(),
        },
      );
      await focusRow(tester, 1);
      await key(tester, LogicalKeyboardKey.keyJ);
      await key(tester, LogicalKeyboardKey.keyJ);
      expect(controller.cursor.value?.row, 3);
      await key(tester, LogicalKeyboardKey.keyK);
      expect(controller.cursor.value?.row, 2);
      await key(tester, LogicalKeyboardKey.keyO);
      expect(activated, [2]);
      // The default keys still work.
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(controller.cursor.value?.row, 3);
      await key(tester, LogicalKeyboardKey.enter);
      expect(activated, [2, 3]);
    });

    testWidgets('DoNothingIntent turns a key off', (tester) async {
      await pump(
        tester,
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.arrowDown): DoNothingIntent(),
          SingleActivator(LogicalKeyboardKey.enter):
              DoNothingAndStopPropagationIntent(),
        },
      );
      await focusRow(tester, 1);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(controller.cursor.value?.row, 1);
      await key(tester, LogicalKeyboardKey.enter);
      expect(activated, isEmpty);
    });

    testWidgets('actions replace what an intent does', (tester) async {
      final moves = <MzTableMove>[];
      await pump(
        tester,
        actions: {
          MzMoveIntent: CallbackAction<MzMoveIntent>(
            onInvoke: (intent) {
              moves.add(intent.move);
              return null;
            },
          ),
        },
      );
      await focusRow(tester, 1);
      await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.pageDown);
      expect(moves, [MzTableMove.down, MzTableMove.pageDown]);
      // The built-in move did not run.
      expect(controller.cursor.value?.row, 1);
      // Other intents keep their built-in action.
      await key(tester, LogicalKeyboardKey.enter);
      expect(activated, [1]);
    });

    testWidgets('a disabled action leaves the key unhandled', (tester) async {
      await pump(tester, actions: {MzActivateIntent: _S1DisabledAction()});
      await focusRow(tester, 1);
      await key(tester, LogicalKeyboardKey.enter);
      expect(activated, isEmpty);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(controller.cursor.value?.row, 2);
    });

    testWidgets('own intents run through the Actions above the table', (
      tester,
    ) async {
      var pings = 0;
      await pump(
        tester,
        shortcuts: const {SingleActivator(LogicalKeyboardKey.keyP): _S1Ping()},
        outer: {_S1Ping: CallbackAction<_S1Ping>(onInvoke: (_) => pings++)},
      );
      await focusRow(tester, 1);
      await key(tester, LogicalKeyboardKey.keyP);
      expect(pings, 1);
    });

    test('defaultShortcuts binds every built-in intent', () {
      final intents = MzTable.defaultShortcuts.values.toSet();
      for (final move in MzTableMove.values) {
        expect(intents, contains(MzMoveIntent(move)));
      }
      expect(
        intents,
        containsAll(const <Intent>[
          MzActivateIntent(),
          MzEditCellIntent(),
          MzCancelIntent(),
          MzToggleRowIntent(),
          MzSelectAllIntent(),
          MzCopyIntent(),
          MzCopyIntent(includeHeaders: true),
          MzPasteIntent(),
          MzCutIntent(),
          MzClearIntent(),
          MzUndoIntent(),
          MzRedoIntent(),
          MzContextMenuIntent(),
        ]),
      );
    });
  });
  group('mz_table_intents_variants_test', () {
    group('default bindings', () {
      Intent? intentOf(
        Map<ShortcutActivator, Intent> map,
        LogicalKeyboardKey key, {
        bool shift = false,
        bool command = false,
        bool apple = false,
      }) {
        for (final MapEntry(key: activator, :value) in map.entries) {
          if (activator is SingleActivator &&
              activator.trigger == key &&
              activator.shift == shift &&
              activator.control == (command && !apple) &&
              activator.meta == (command && apple) &&
              !activator.alt) {
            return value;
          }
        }
        return null;
      }

      for (final platform in [TargetPlatform.windows, TargetPlatform.macOS]) {
        final apple = platform == TargetPlatform.macOS;
        final map = MzTable.defaultShortcutsFor(platform);
        Intent? of(
          LogicalKeyboardKey key, {
          bool shift = false,
          bool command = false,
        }) => intentOf(map, key, shift: shift, command: command, apple: apple);

        test('every modifier variant that worked before ($platform)', () {
          // With the command key the arrows go to the data's edge (the
          // keyboard decision: Control+Arrow, Command+Arrow on Apple).
          final moves = {
            LogicalKeyboardKey.arrowUp: (MzTableMove.up, MzTableMove.firstRow),
            LogicalKeyboardKey.arrowDown: (
              MzTableMove.down,
              MzTableMove.lastRow,
            ),
            LogicalKeyboardKey.arrowLeft: (
              MzTableMove.left,
              MzTableMove.leftEdge,
            ),
            LogicalKeyboardKey.arrowRight: (
              MzTableMove.right,
              MzTableMove.rightEdge,
            ),
            LogicalKeyboardKey.pageUp: (MzTableMove.pageUp, MzTableMove.pageUp),
            LogicalKeyboardKey.pageDown: (
              MzTableMove.pageDown,
              MzTableMove.pageDown,
            ),
          };
          for (final MapEntry(:key, value: (move, edge)) in moves.entries) {
            expect(of(key), MzMoveIntent(move));
            expect(of(key, shift: true), MzExtendRangeIntent(move));
            expect(of(key, command: true), MzMoveIntent(edge));
            expect(
              of(key, shift: true, command: true),
              MzExtendRangeIntent(edge),
            );
          }
          expect(
            of(LogicalKeyboardKey.home),
            const MzMoveIntent(MzTableMove.rowStart),
          );
          expect(
            of(LogicalKeyboardKey.home, shift: true),
            const MzExtendRangeIntent(MzTableMove.rowStart),
          );
          expect(
            of(LogicalKeyboardKey.home, command: true),
            const MzMoveIntent(MzTableMove.tableStart),
          );
          expect(
            of(LogicalKeyboardKey.end, shift: true, command: true),
            const MzExtendRangeIntent(MzTableMove.tableEnd),
          );
          for (final (shift, command) in [
            (false, false),
            (true, false),
            (false, true),
            (true, true),
          ]) {
            for (final key in [
              LogicalKeyboardKey.enter,
              LogicalKeyboardKey.numpadEnter,
            ]) {
              expect(
                of(key, shift: shift, command: command),
                isA<MzActivateIntent>(),
              );
            }
            expect(
              of(LogicalKeyboardKey.f2, shift: shift, command: command),
              isA<MzEditCellIntent>(),
            );
            expect(
              of(LogicalKeyboardKey.escape, shift: shift, command: command),
              isA<MzCancelIntent>(),
            );
            expect(
              of(LogicalKeyboardKey.space, shift: shift, command: command),
              isA<MzToggleRowIntent>(),
            );
            expect(
              of(
                LogicalKeyboardKey.contextMenu,
                shift: shift,
                command: command,
              ),
              isA<MzContextMenuIntent>(),
            );
            expect(
              of(LogicalKeyboardKey.tab, shift: shift, command: command),
              // Control+Tab leaves the table; Command+Tab (Apple) moves.
              command && !apple
                  ? MzLeaveTableIntent(forward: !shift)
                  : MzMoveIntent(
                      shift ? MzTableMove.previousCell : MzTableMove.nextCell,
                    ),
            );
          }
          for (final shift in [false, true]) {
            expect(
              of(LogicalKeyboardKey.delete, shift: shift),
              isA<MzClearIntent>(),
            );
            expect(
              of(LogicalKeyboardKey.backspace, shift: shift),
              isA<MzClearIntent>(),
            );
            expect(
              of(LogicalKeyboardKey.keyA, shift: shift, command: true),
              isA<MzSelectAllIntent>(),
            );
            expect(
              of(LogicalKeyboardKey.keyV, shift: shift, command: true),
              isA<MzPasteIntent>(),
            );
            expect(
              of(LogicalKeyboardKey.keyX, shift: shift, command: true),
              isA<MzCutIntent>(),
            );
            expect(
              of(LogicalKeyboardKey.keyY, shift: shift, command: true),
              isA<MzRedoIntent>(),
            );
          }
          // Control+Delete was never a clear.
          expect(of(LogicalKeyboardKey.delete, command: true), isNull);
          expect(
            of(LogicalKeyboardKey.keyC, command: true),
            const MzCopyIntent(),
          );
          expect(
            of(LogicalKeyboardKey.keyC, shift: true, command: true),
            const MzCopyIntent(includeHeaders: true),
          );
          expect(
            of(LogicalKeyboardKey.keyZ, command: true),
            isA<MzUndoIntent>(),
          );
          expect(
            of(LogicalKeyboardKey.keyZ, shift: true, command: true),
            isA<MzRedoIntent>(),
          );
          expect(
            of(LogicalKeyboardKey.f10, shift: true),
            isA<MzContextMenuIntent>(),
          );
        });
      }
    });

    group('row mode', () {
      testWidgets('Shift and Control with an arrow move the focused row', (
        tester,
      ) async {
        final controller = _s2Controller();
        await tester.pumpWidget(
          _s2Host(
            _s2Table(
              controller: controller,
              navigation: const MzTableNavigation.rows(),
              rows: _s2AppRows(),
            ),
          ),
        );
        await _s2FocusRow(tester, 1);
        await _s2Press(tester, LogicalKeyboardKey.arrowDown, shift: true);
        expect(_s2Row(controller), 2);
        // Control+Down: the last row.
        await _s2Press(tester, LogicalKeyboardKey.arrowDown, control: true);
        expect(_s2Row(controller), 4);
        await _s2Press(tester, LogicalKeyboardKey.home, shift: true);
        expect(_s2Row(controller), 0);
        await _s2Press(tester, LogicalKeyboardKey.end, shift: true);
        expect(_s2Row(controller), 4);
        await _s2Press(tester, LogicalKeyboardKey.pageUp, shift: true);
        expect(_s2Row(controller), lessThan(4));
      });

      testWidgets('Shift+Enter activates and Shift+Space toggles the row', (
        tester,
      ) async {
        final controller = _s2Controller();
        final activated = <int>[];
        final rows = _s2AppRows();
        await tester.pumpWidget(
          _s2Host(
            _s2Table(
              controller: controller,
              navigation: MzTableNavigation.rows(
                onCellActivate: (event) => activated.add(event.row),
              ),
              rows: rows,
            ),
          ),
        );
        await _s2FocusRow(tester, 1);
        controller.range.clear();
        await _s2Press(tester, LogicalKeyboardKey.enter, shift: true);
        expect(activated, [1]);
        await _s2Press(tester, LogicalKeyboardKey.space, shift: true);
        expect(rows.rows.contains(1), isTrue);
      });
    });

    group('cell and range mode', () {
      Future<MzTableController> pump(
        WidgetTester tester, {
        bool range = false,
        bool checkbox = false,
        List<MzCellRange>? clears,
      }) async {
        final controller = _s2Controller();
        final node = _s2Node();
        final rows = _s2AppRows();
        await tester.pumpWidget(
          _s2Host(
            _s2Table(
              controller: controller,
              navigation: const MzTableNavigation.cells(),
              focusNode: node,
              rows: rows,
              clipboard: MzTableClipboard(
                onClear: switch (clears) {
                  final clears? => (event) => clears.addAll(event.ranges),
                  null => null,
                },
              ),
              selection: MzTableSelection.rows(
                selected: rows.value,
                onChanged: (change) => rows.take(change.applyTo(rows.value)),
                selectOnTap: null,
                checkboxColumn: checkbox ? const MzCheckboxColumn() : null,
                cells: MzTableSelection.cells(range: range, columns: true),
              ),
              editing: const MzTableEditing(),
            ),
          ),
        );
        controller.cursor.focusCell(1, 'a', rowKey: 1);
        node.requestFocus();
        await tester.pump();
        return controller;
      }

      testWidgets('Control+arrow moves the focused cell to the data edge', (
        tester,
      ) async {
        final controller = await pump(tester);
        await _s2Press(tester, LogicalKeyboardKey.arrowRight, control: true);
        expect(_s2Column(controller), 'c');
        await _s2Press(tester, LogicalKeyboardKey.arrowDown, control: true);
        expect(_s2Row(controller), 4);
      });

      testWidgets('Shift+arrow moves the focused cell outside range mode', (
        tester,
      ) async {
        final controller = await pump(tester);
        await _s2Press(tester, LogicalKeyboardKey.arrowRight, shift: true);
        expect(_s2Column(controller), 'b');
        // As a plain arrow: the focused cell alone is selected.
        expect(controller.range.ranges, const [MzCellRange.cell(1, 'b')]);
      });

      testWidgets('Shift+arrow extends the range from its anchor', (
        tester,
      ) async {
        final controller = await pump(tester, range: true);
        await _s2Press(tester, LogicalKeyboardKey.arrowRight, shift: true);
        expect(controller.range.ranges, const [MzCellRange(1, 'a', 1, 'b')]);
        await _s2Press(tester, LogicalKeyboardKey.arrowDown, shift: true);
        expect(controller.range.ranges, const [MzCellRange(1, 'a', 2, 'b')]);
        expect(_s2Row(controller), 2);
        expect(_s2Column(controller), 'b');
        await _s2Press(tester, LogicalKeyboardKey.arrowLeft, shift: true);
        expect(controller.range.ranges, const [MzCellRange(1, 'a', 2, 'a')]);
        await _s2Press(tester, LogicalKeyboardKey.end, shift: true);
        expect(controller.range.ranges, const [MzCellRange(1, 'a', 2, 'c')]);
        await _s2Press(
          tester,
          LogicalKeyboardKey.home,
          shift: true,
          control: true,
        );
        expect(controller.range.ranges, const [MzCellRange(1, 'a', 0, 'a')]);
        // A plain arrow moves the focus and collapses the range to it.
        await _s2Press(tester, LogicalKeyboardKey.arrowDown);
        expect(_s2Row(controller), 1);
        expect(controller.range.ranges, const [MzCellRange(1, 'a', 1, 'a')]);
      });

      testWidgets('Shift+arrow extends a range set by code', (tester) async {
        final controller = await pump(tester, range: true);
        // The cursor stays at (1, a), on the range's end row.
        controller.range
          ..startRange(0, 'a')
          ..extendRange(1, 'b');
        await tester.pump();
        await _s2Press(tester, LogicalKeyboardKey.arrowRight, shift: true);
        expect(controller.range.ranges, const [MzCellRange(0, 'a', 1, 'c')]);
      });

      testWidgets('Shift+arrow from any cell inside a range set by code '
          'continues it', (tester) async {
        final controller = await pump(tester, range: true);
        // The cursor stays at (1, a): inside the range, on neither its end
        // row nor its end column.
        controller.range
          ..startRange(0, 'a')
          ..extendRange(2, 'b');
        await tester.pump();
        await _s2Press(tester, LogicalKeyboardKey.arrowRight, shift: true);
        expect(controller.range.ranges, const [MzCellRange(0, 'a', 2, 'c')]);
        expect(_s2Row(controller), 2);
        expect(_s2Column(controller), 'c');
      });

      testWidgets('Shift+arrow outside a range set by code starts a new one', (
        tester,
      ) async {
        final controller = await pump(tester, range: true);
        // The cursor stays at (1, a), outside the range.
        controller.range
          ..startRange(2, 'b')
          ..extendRange(3, 'c');
        await tester.pump();
        await _s2Press(tester, LogicalKeyboardKey.arrowRight, shift: true);
        expect(controller.range.ranges, const [MzCellRange(1, 'a', 1, 'b')]);
      });

      testWidgets('after select all, Shift+Up starts at the focused cell, '
          'which select all leaves where it was', (tester) async {
        final controller = await pump(tester, range: true);
        // The range Ctrl+A makes over cells (`MzRangeSelect.selectAll`): it
        // runs to the last row, whatever comes, so it has no end cell to go
        // on from.
        controller.range.setRange(
          const MzCellRange(0, 'a', MzCellRange.lastRow, 'c'),
        );
        await tester.pump();
        await _s2Press(tester, LogicalKeyboardKey.arrowUp, shift: true);
        expect(controller.range.ranges, const [MzCellRange(1, 'a', 0, 'a')]);
        expect(_s2Row(controller), 0);
      });

      testWidgets('a range stays out of the checkbox column', (tester) async {
        final controller = await pump(tester, range: true, checkbox: true);
        await _s2Press(tester, LogicalKeyboardKey.arrowRight, shift: true);
        expect(controller.range.ranges, const [MzCellRange(1, 'a', 1, 'b')]);
        // Shift+Left past column a reaches the checkbox cell: the range
        // keeps its last data column, as a drag over the column does.
        await _s2Press(tester, LogicalKeyboardKey.arrowLeft, shift: true);
        await _s2Press(tester, LogicalKeyboardKey.arrowLeft, shift: true);
        expect(controller.range.ranges, const [MzCellRange(1, 'a', 1, 'a')]);
        // A plain move onto the checkbox cell leaves the range.
        await _s2Press(tester, LogicalKeyboardKey.arrowRight);
        await _s2Press(tester, LogicalKeyboardKey.arrowRight, shift: true);
        await _s2Press(tester, LogicalKeyboardKey.arrowLeft);
        expect(controller.range.ranges, const [MzCellRange.cell(1, 'a')]);
        await _s2Press(tester, LogicalKeyboardKey.arrowLeft);
        expect(_s2Column(controller), 'select');
        expect(controller.range.ranges, const [MzCellRange.cell(1, 'a')]);
      });

      testWidgets('Shift+arrow extends a range dragged with the mouse', (
        tester,
      ) async {
        final controller = await pump(tester, range: true);
        // The drag leaves the cursor where it pressed, at the anchor.
        final drag = await tester.startGesture(
          tester.getCenter(find.text('a0')),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await drag.moveTo(tester.getCenter(find.text('b1')));
        await tester.pump();
        await drag.up();
        await tester.pump();
        expect(controller.range.ranges, const [MzCellRange(0, 'a', 1, 'b')]);
        await _s2Press(tester, LogicalKeyboardKey.arrowRight, shift: true);
        expect(controller.range.ranges, const [MzCellRange(0, 'a', 1, 'c')]);
      });

      testWidgets(
        'Shift+arrow after a plain arrow starts at the focused cell',
        (tester) async {
          final controller = await pump(tester, range: true);
          controller.cursor.focusCell(0, 'a', rowKey: 0);
          await tester.pump();
          await _s2Press(tester, LogicalKeyboardKey.arrowRight, shift: true);
          expect(controller.range.ranges, const [MzCellRange(0, 'a', 0, 'b')]);
          // Plain moves take the focus to (3, b), and the range with it.
          for (var i = 0; i < 3; i++) {
            await _s2Press(tester, LogicalKeyboardKey.arrowDown);
          }
          expect(_s2Row(controller), 3);
          expect(controller.range.ranges, const [MzCellRange(3, 'b', 3, 'b')]);
          // Like a spreadsheet: a new range from the focused cell.
          await _s2Press(tester, LogicalKeyboardKey.arrowDown, shift: true);
          expect(_s2Row(controller), 4);
          expect(_s2Column(controller), 'b');
          expect(controller.range.ranges, const [MzCellRange(3, 'b', 4, 'b')]);
          // Further Shift+arrows keep extending that range.
          await _s2Press(tester, LogicalKeyboardKey.arrowLeft, shift: true);
          expect(controller.range.ranges, const [MzCellRange(3, 'b', 4, 'a')]);
        },
      );

      testWidgets('a click after plain arrows makes Shift+arrow extend again', (
        tester,
      ) async {
        final controller = await pump(tester, range: true);
        await _s2Press(tester, LogicalKeyboardKey.arrowDown);
        await tester.tap(find.text('c3'), kind: PointerDeviceKind.mouse);
        await tester.pump();
        expect(controller.range.ranges, const [MzCellRange(3, 'c', 3, 'c')]);
        await _s2Press(tester, LogicalKeyboardKey.arrowUp, shift: true);
        expect(controller.range.ranges, const [MzCellRange(3, 'c', 2, 'c')]);
      });

      testWidgets('Shift+arrow extends the range over group rows', (
        tester,
      ) async {
        final controller = _s2Controller();
        final node = _s2Node();
        MzTableGroup group(String key) => MzTableGroup(
          key: key,
          columnId: 'a',
          value: key,
          depth: 0,
          count: 2,
          collapsed: false,
        );
        // g0, 0, 1, g1, 2, 3.
        final entries = <Object>[group('g0'), 0, 1, group('g1'), 2, 3];
        MzTableRowKind kindAt(int i) => entries[i] is MzTableGroup
            ? const MzTableRowKind.group(level: 0)
            : MzTableRowKind.row;
        await tester.pumpWidget(
          _s2Host(
            MzTable(
              controller: controller,
              columns: _s2Columns,
              focusNode: node,
              delegate: MzTableBuilderDelegate(
                rowCount: entries.length,
                rowKey: (i) => i,
                rowKindAt: kindAt,
                // A data row's group: the group row above it (the groups
                // have one level, so a group row is in none).
                groupRowOf: (i) {
                  if (kindAt(i).isGroup) return null;
                  for (var at = i; at >= 0; at--) {
                    if (kindAt(at).isGroup) return at;
                  }
                  return null;
                },
                groupAt: (i) => switch (entries[i]) {
                  final MzTableGroup group => group,
                  _ => null,
                },
              ),
              grouping: const MzTableGrouping(),
              navigation: const MzTableNavigation.cells(),
              selection: const MzTableSelection.cells(),
              editing: const MzTableEditing(),
            ),
          ),
        );
        // Item 0 is row 1.
        controller.cursor.focusCell(1, 'a', rowKey: 1);
        node.requestFocus();
        await tester.pump();
        // The range is by row index: item 1 is row 2, item 2 row 4.
        await _s2Press(tester, LogicalKeyboardKey.arrowDown, shift: true);
        expect(controller.range.ranges, const [MzCellRange(1, 'a', 2, 'a')]);
        expect(_s2Row(controller), 2);
        await _s2Press(tester, LogicalKeyboardKey.arrowDown, shift: true);
        expect(controller.range.ranges, const [MzCellRange(1, 'a', 4, 'a')]);
        expect(_s2Row(controller), 4);
        await _s2Press(tester, LogicalKeyboardKey.arrowUp, shift: true);
        expect(controller.range.ranges, const [MzCellRange(1, 'a', 2, 'a')]);
        await _s2Press(tester, LogicalKeyboardKey.arrowUp, shift: true);
        expect(controller.range.ranges, const [MzCellRange(1, 'a', 1, 'a')]);
        // Nothing above the first group's rows: the range stays, and so
        // does the focus, on its end. Legacy put the focus on the group row
        // here, and kept it on the range's end in its cell_groups test
        // (grouping/mz_table_grouping_keys_test, "Shift+Up to a group row
        // with no row above reveals the range's end, where the focus
        // stays"): the one rule keeps the focus (for a ruling, st9d report).
        await _s2Press(tester, LogicalKeyboardKey.arrowUp, shift: true);
        expect(controller.range.ranges, const [MzCellRange(1, 'a', 1, 'a')]);
        expect(_s2Row(controller), 1);
      });

      testWidgets('Shift+Delete clears the range', (tester) async {
        final clears = <MzCellRange>[];
        final controller = await pump(tester, range: true, clears: clears);
        controller.range.startRange(1, 'a');
        await tester.pump();
        await _s2Press(tester, LogicalKeyboardKey.delete, shift: true);
        expect(clears, const [MzCellRange(1, 'a', 1, 'a')]);
      });
    });

    group('overrides', () {
      testWidgets('callingAction reports a disabled built-in as disabled', (
        tester,
      ) async {
        final controller = _s2Controller();
        KeyEventResult? seen;
        await tester.pumpWidget(
          _s2Host(
            Focus(
              // Sees the key only when the table leaves it unhandled.
              onKeyEvent: (_, event) {
                if (event is KeyDownEvent &&
                    event.logicalKey == LogicalKeyboardKey.keyC) {
                  seen = KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              // No range selection: copy is disabled.
              child: _s2Table(
                controller: controller,
                navigation: MzTableNavigation.rows(
                  actions: {MzCopyIntent: _S2AskBuiltIn()},
                ),
                rows: _s2AppRows(),
              ),
            ),
          ),
        );
        await _s2FocusRow(tester, 1);
        await _s2Press(tester, LogicalKeyboardKey.keyC, control: true);
        expect(seen, KeyEventResult.handled);
      });

      testWidgets(
        'an override can fall back to the built-in via callingAction',
        (tester) async {
          final controller = _s2Controller();
          var calls = 0;
          await tester.pumpWidget(
            _s2Host(
              Actions(
                actions: {MzMoveIntent: _S2Delegating(() => calls++)},
                child: _s2Table(
                  controller: controller,
                  navigation: const MzTableNavigation.rows(),
                  rows: _s2AppRows(),
                ),
              ),
            ),
          );
          await _s2FocusRow(tester, 1);
          await _s2Press(tester, LogicalKeyboardKey.arrowDown);
          expect(calls, 1);
          expect(_s2Row(controller), 2);
        },
      );

      testWidgets('an MzTableNavigation.actions override gets callingAction '
          'too', (tester) async {
        final controller = _s2Controller();
        var calls = 0;
        await tester.pumpWidget(
          _s2Host(
            _s2Table(
              controller: controller,
              navigation: MzTableNavigation.rows(
                actions: {MzMoveIntent: _S2Delegating(() => calls++)},
              ),
              rows: _s2AppRows(),
            ),
          ),
        );
        await _s2FocusRow(tester, 1);
        await _s2Press(tester, LogicalKeyboardKey.arrowDown);
        expect(calls, 1);
        expect(_s2Row(controller), 2);
      });

      testWidgets('MzTableNavigation.actions runs an app intent bound in '
          'shortcuts', (tester) async {
        final controller = _s2Controller();
        var calls = 0;
        await tester.pumpWidget(
          _s2Host(
            _s2Table(
              controller: controller,
              navigation: MzTableNavigation.rows(
                shortcuts: const {
                  SingleActivator(LogicalKeyboardKey.keyJ): _S2AppIntent(),
                },
                actions: {
                  _S2AppIntent: CallbackAction<_S2AppIntent>(
                    onInvoke: (_) => calls++,
                  ),
                },
              ),
              rows: _s2AppRows(),
            ),
          ),
        );
        await _s2FocusRow(tester, 1);
        await _s2Press(tester, LogicalKeyboardKey.keyJ);
        expect(calls, 1);
      });

      testWidgets('an ancestor Actions rebuild keeps the rows', (tester) async {
        var cellBuilds = 0;
        final columns = [
          MzColumn(
            id: 'a',
            width: const MzColumnWidth.fixed(100),
            cellBuilder: (_, cell) {
              cellBuilds++;
              return Text('a${cell.row}');
            },
          ),
        ];
        final controller = _s2Controller();
        final rows = _s2AppRows();
        late StateSetter rebuild;
        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return Actions(
                  actions: {
                    MzActivateIntent: CallbackAction<MzActivateIntent>(
                      onInvoke: (_) => null,
                    ),
                  },
                  child: AppRowsBuilder(
                    rows: rows,
                    builder: (_, selected) => MzTable(
                      delegate: MzTableBuilderDelegate(
                        rowCount: 5,
                        rowKey: (i) => i,
                        dataVersion: 1,
                      ),
                      controller: controller,
                      columns: columns,
                      navigation: const MzTableNavigation.rows(),
                      selection: _s2RowSelection(rows),
                    ),
                  ),
                );
              },
            ),
          ),
        );
        await tester.tap(find.text('a1'));
        await tester.pump(const Duration(milliseconds: 500));
        // Runs the override once: the lookup above the table happens.
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        final before = cellBuilds;
        final cell = tester.element(find.text('a1'));
        rebuild(() {});
        await tester.pump();
        // Contract A5 (ruling A9-6; rewritten from 0 by ix1): the table build
        // builds each app cell on screen once, and the cells keep their
        // elements.
        expect(cellBuilds - before, 5);
        expect(tester.element(find.text('a1')), same(cell));
      });
    });

    testWidgets('AltGr characters start an edit (Control+Alt is text)', (
      tester,
    ) async {
      final controller = _s2Controller();
      final node = _s2Node();
      await tester.pumpWidget(
        _s2Host(
          _s2Table(
            controller: controller,
            columns: [
              MzColumn(
                id: 'name',
                width: const MzColumnWidth.fixed(150),
                text: (i) => 'a',
                value: (i) => 'a',
                editor: textEditor,
              ),
            ],
            focusNode: node,
            navigation: const MzTableNavigation.cells(),
            rows: _s2AppRows(),
            // The old activeCells: editors open with editing on.
            editing: const MzTableEditing(),
          ),
        ),
      );
      controller.cursor.focusCell(0, 'name', rowKey: 0);
      node.requestFocus();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyQ, character: '@');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      await tester.pump();
      expect(find.byType(EditableText), findsOneWidget);
    });
  });

  group('regressions & coverage', () {
    test('intent equality, hashCode, diagnostics, and MzColumnKeyAction', () {
      const m1 = MzMoveIntent.extendingRange(MzTableMove.down);
      const m2 = MzMoveIntent.extendingRange(MzTableMove.down);
      expect(m1, m2);
      expect(m1.hashCode, m2.hashCode);
      expect(m1.toString(), contains('extends'));

      const e1 = MzExtendRangeIntent(MzTableMove.right);
      expect(e1.toString(), contains('right'));

      const c1 = MzMoveColumnIntent(left: true);
      const c2 = MzMoveColumnIntent(left: true);
      expect(c1, c2);
      expect(c1.hashCode, c2.hashCode);
      expect(c1, isNot(const MzMoveColumnIntent(left: false)));

      const cp = MzCopyIntent(includeHeaders: true);
      expect(cp.toString(), contains('headers'));

      Object? acted;
      var enabled = false;
      final action = MzColumnKeyAction<MzMoveColumnIntent>(() => enabled, (
        intent,
        col,
      ) {
        acted = col;
        return true;
      }, () => 'colA');
      expect(action.isEnabled(c1), isFalse);
      enabled = true;
      expect(action.isEnabled(c1), isTrue);
      expect(action.invoke(c1), isTrue);
      expect(acted, 'colA');
    });

    test('MzMoveIntent.extendingRange sets extendsRange', () {
      var move = MzTableMove.right;
      final intent = MzMoveIntent.extendingRange(move);
      expect(intent.move, MzTableMove.right);
      expect(intent.extendsRange, isTrue);
      move = MzTableMove.left;
      expect(MzMoveIntent.extendingRange(move).move, MzTableMove.left);
    });
  });
}
