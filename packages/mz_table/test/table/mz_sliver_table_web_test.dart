@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import '../support/clipboard_harness.dart';
import '../support/edit_harness.dart';
import '../support/table_harness.dart';

/// Queries DOM elements matching [selector] in the real browser document.
int _domCount(String selector) {
  final doc = globalContext['document']! as JSObject;
  final nodes = doc.callMethod<JSObject>(
    'querySelectorAll'.toJS,
    selector.toJS,
  );
  return (nodes['length']! as JSNumber).toDartInt;
}

/// Installs a mock handler on `SystemChannels.contextMenu` so
/// `BrowserContextMenu.disableContextMenu` / `enableContextMenu` settle under
/// `TestWidgetsFlutterBinding` and records every channel call.
List<String> _installContextMenuChannel(WidgetTester tester) {
  final calls = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.contextMenu,
    (call) async {
      calls.add(call.method);
      return null;
    },
  );
  addTearDown(() async {
    if (!BrowserContextMenu.enabled) {
      await BrowserContextMenu.enableContextMenu();
    }
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.contextMenu,
      null,
    );
  });
  return calls;
}

/// Pumps frames so async `SystemChannels.contextMenu` calls settle and update
/// `BrowserContextMenu.enabled`.
Future<void> _settleContextMenu(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

Widget _contextMenuBuilder(
  BuildContext context,
  MzTableContextMenuDetails details,
) => MzTableContextMenu(
  details: details,
  sections: [
    [ContextMenuButtonItem(label: 'Inspect', onPressed: () {})],
  ],
);

void main() {
  assert(kIsWeb, 'mz_sliver_table_web_test must run on the browser platform');

  group('BrowserContextMenu on web (kIsWeb paths)', () {
    testWidgets(
      'table without context menu, column menu, or secondary tap leaves '
      'BrowserContextMenu enabled',
      (tester) async {
        final calls = _installContextMenuChannel(tester);
        expect(BrowserContextMenu.enabled, isTrue);
        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: 5,
            columns: testColumns(more: 1),
            itemExtent: 36,
          ),
        );
        await _settleContextMenu(tester);
        expect(calls, isEmpty);
        expect(BrowserContextMenu.enabled, isTrue);

        await tester.pumpWidget(const SizedBox.shrink());
        await _settleContextMenu(tester);
        expect(calls, isEmpty);
        expect(BrowserContextMenu.enabled, isTrue);
      },
    );

    testWidgets(
      'single table with contextMenuBuilder keeps BrowserContextMenu enabled '
      'outside the table, disables on pointer enter, and re-enables on exit '
      'or dispose',
      (tester) async {
        final calls = _installContextMenuChannel(tester);
        expect(BrowserContextMenu.enabled, isTrue);
        await pumpTable(
          tester,
          Padding(
            padding: const EdgeInsets.only(top: 60),
            child: MzTable.builder(
              rowCount: 5,
              columns: testColumns(more: 1),
              itemExtent: 36,
              contextMenuBuilder: _contextMenuBuilder,
            ),
          ),
        );
        await _settleContextMenu(tester);
        // Before pointer enters the table, right-click outside stays enabled.
        expect(calls, isEmpty);
        expect(BrowserContextMenu.enabled, isTrue);

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: const Offset(10, 10));
        await _settleContextMenu(tester);
        expect(calls, isEmpty);
        expect(BrowserContextMenu.enabled, isTrue);

        // Moving inside the table disables the browser context menu.
        await mouse.moveTo(const Offset(100, 120));
        await _settleContextMenu(tester);
        expect(calls, ['disableContextMenu']);
        expect(BrowserContextMenu.enabled, isFalse);

        // Moving back outside the table re-enables the browser context menu.
        await mouse.moveTo(const Offset(10, 10));
        await _settleContextMenu(tester);
        expect(calls, ['disableContextMenu', 'enableContextMenu']);
        expect(BrowserContextMenu.enabled, isTrue);

        // Entering again and disposing while hovered also re-enables.
        await mouse.moveTo(const Offset(100, 120));
        await _settleContextMenu(tester);
        expect(BrowserContextMenu.enabled, isFalse);

        await tester.pumpWidget(const SizedBox.shrink());
        await _settleContextMenu(tester);
        expect(BrowserContextMenu.enabled, isTrue);
      },
    );

    testWidgets(
      'single table with columnMenu disables BrowserContextMenu while hovered '
      'and re-enables on exit or dispose',
      (tester) async {
        final calls = _installContextMenuChannel(tester);
        expect(BrowserContextMenu.enabled, isTrue);
        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: 5,
            columns: testColumns(more: 1),
            itemExtent: 36,
            columnMenu: const MzColumnMenu(),
          ),
        );
        await _settleContextMenu(tester);
        expect(calls, isEmpty);
        expect(BrowserContextMenu.enabled, isTrue);

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: const Offset(100, 60));
        await _settleContextMenu(tester);
        expect(calls, ['disableContextMenu']);
        expect(BrowserContextMenu.enabled, isFalse);

        await tester.pumpWidget(const SizedBox.shrink());
        await _settleContextMenu(tester);
        expect(calls, ['disableContextMenu', 'enableContextMenu']);
        expect(BrowserContextMenu.enabled, isTrue);
      },
    );

    testWidgets(
      'single table with onRowSecondaryTap disables BrowserContextMenu while '
      'hovered and re-enables on dispose',
      (tester) async {
        final calls = _installContextMenuChannel(tester);
        expect(BrowserContextMenu.enabled, isTrue);
        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: 5,
            columns: testColumns(more: 1),
            itemExtent: 36,
            gestures: MzTableGestures(onRowSecondaryTap: (_) {}),
          ),
        );
        await _settleContextMenu(tester);
        expect(calls, isEmpty);
        expect(BrowserContextMenu.enabled, isTrue);

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: const Offset(100, 60));
        await _settleContextMenu(tester);
        expect(calls, ['disableContextMenu']);
        expect(BrowserContextMenu.enabled, isFalse);

        await tester.pumpWidget(const SizedBox.shrink());
        await _settleContextMenu(tester);
        expect(calls, ['disableContextMenu', 'enableContextMenu']);
        expect(BrowserContextMenu.enabled, isTrue);
      },
    );

    testWidgets(
      'dynamic contextMenu toggle null <-> non-null toggles BrowserContextMenu '
      'while hovered and avoids redundant channel calls',
      (tester) async {
        final calls = _installContextMenuChannel(tester);

        Widget buildTable({
          bool hasContextMenu = false,
          bool hasColumnMenu = false,
          bool hasSecondaryTap = false,
        }) => MzTable.builder(
          rowCount: 4,
          columns: testColumns(more: 1),
          itemExtent: 36,
          contextMenuBuilder: hasContextMenu ? _contextMenuBuilder : null,
          columnMenu: hasColumnMenu ? const MzColumnMenu() : null,
          gestures: hasSecondaryTap
              ? MzTableGestures(onRowSecondaryTap: (_) {})
              : null,
        );

        await pumpTable(tester, buildTable());
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: const Offset(100, 60));
        await _settleContextMenu(tester);
        expect(calls, isEmpty);
        expect(BrowserContextMenu.enabled, isTrue);

        // null -> contextMenuBuilder
        await pumpTable(tester, buildTable(hasContextMenu: true));
        await _settleContextMenu(tester);
        expect(calls, ['disableContextMenu']);
        expect(BrowserContextMenu.enabled, isFalse);

        // Switching from contextMenuBuilder to columnMenu keeps menu off
        // without calling enable/disable again (early return).
        await pumpTable(tester, buildTable(hasColumnMenu: true));
        await _settleContextMenu(tester);
        expect(calls, ['disableContextMenu']);
        expect(BrowserContextMenu.enabled, isFalse);

        // Toggle all off -> re-enables.
        await pumpTable(tester, buildTable());
        await _settleContextMenu(tester);
        expect(calls, ['disableContextMenu', 'enableContextMenu']);
        expect(BrowserContextMenu.enabled, isTrue);

        // Toggle back on via onRowSecondaryTap -> disables again.
        await pumpTable(tester, buildTable(hasSecondaryTap: true));
        await _settleContextMenu(tester);
        expect(calls, [
          'disableContextMenu',
          'enableContextMenu',
          'disableContextMenu',
        ]);
        expect(BrowserContextMenu.enabled, isFalse);

        // Dispose while disabled -> re-enables.
        await tester.pumpWidget(const SizedBox.shrink());
        await _settleContextMenu(tester);
        expect(calls, [
          'disableContextMenu',
          'enableContextMenu',
          'disableContextMenu',
          'enableContextMenu',
        ]);
        expect(BrowserContextMenu.enabled, isTrue);
      },
    );

    testWidgets(
      'nested tables: hovering inner keeps menu disabled until both release',
      (tester) async {
        final calls = _installContextMenuChannel(tester);

        Widget buildOuter({required bool expanded}) => MzTable.builder(
          rowCount: 6,
          rowKey: (i) => i,
          columns: testColumns(more: 1),
          itemExtent: 36,
          contextMenuBuilder: _contextMenuBuilder,
          rowDetails: MzRowDetails(
            expanded: expanded ? const {0} : const {},
            builder: (context, index) => SizedBox(
              height: 120,
              child: MzTable.builder(
                rowCount: 2,
                columns: testColumns(more: 0),
                itemExtent: 30,
                contextMenuBuilder: _contextMenuBuilder,
              ),
            ),
          ),
        );

        await pumpTable(tester, buildOuter(expanded: true));
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        // Hover over the expanded inner table (header ~40 + row0 36 = 76;
        // detail panel sits at y = 76..196).
        await mouse.addPointer(location: const Offset(100, 130));
        await _settleContextMenu(tester);
        expect(calls, ['disableContextMenu']);
        expect(BrowserContextMenu.enabled, isFalse);

        // Collapsing row details unmounts inner; pointer is still on outer.
        await pumpTable(tester, buildOuter(expanded: false));
        await _settleContextMenu(tester);
        expect(calls, ['disableContextMenu']);
        expect(BrowserContextMenu.enabled, isFalse);

        // Unmounting outer table restores the browser menu.
        await tester.pumpWidget(const SizedBox.shrink());
        await _settleContextMenu(tester);
        expect(calls, ['disableContextMenu', 'enableContextMenu']);
        expect(BrowserContextMenu.enabled, isTrue);
      },
    );

    testWidgets(
      'nested table under outer table without context menu manages its own '
      'BrowserContextMenu disable/enable lifecycle',
      (tester) async {
        final calls = _installContextMenuChannel(tester);

        Widget buildOuter({required bool expanded}) => MzTable.builder(
          rowCount: 2,
          rowKey: (i) => i,
          columns: testColumns(more: 1),
          itemExtent: 36,
          rowDetails: MzRowDetails(
            expanded: expanded ? const {0} : const {},
            builder: (context, index) => SizedBox(
              height: 120,
              child: MzTable.builder(
                rowCount: 2,
                columns: testColumns(more: 0),
                itemExtent: 30,
                contextMenuBuilder: _contextMenuBuilder,
              ),
            ),
          ),
        );

        await pumpTable(tester, buildOuter(expanded: false));
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: const Offset(100, 130));
        await _settleContextMenu(tester);
        expect(calls, isEmpty);
        expect(BrowserContextMenu.enabled, isTrue);

        // Expanding mounts inner table under the pointer -> disables.
        await pumpTable(tester, buildOuter(expanded: true));
        await _settleContextMenu(tester);
        expect(calls, ['disableContextMenu']);
        expect(BrowserContextMenu.enabled, isFalse);

        // Collapsing unmounts inner table -> re-enables.
        await pumpTable(tester, buildOuter(expanded: false));
        await _settleContextMenu(tester);
        expect(calls, ['disableContextMenu', 'enableContextMenu']);
        expect(BrowserContextMenu.enabled, isTrue);
      },
    );

    testWidgets(
      'nested tables: outer toggling contextMenuBuilder to null while inner '
      'still has one keeps BrowserContextMenu disabled until inner unmounts',
      (tester) async {
        final calls = _installContextMenuChannel(tester);

        Widget buildOuter({required bool outerMenu, required bool expanded}) =>
            MzTable.builder(
              rowCount: 2,
              rowKey: (i) => i,
              columns: testColumns(more: 1),
              itemExtent: 36,
              contextMenuBuilder: outerMenu ? _contextMenuBuilder : null,
              rowDetails: MzRowDetails(
                expanded: expanded ? const {0} : const {},
                builder: (context, index) => SizedBox(
                  height: 120,
                  child: MzTable.builder(
                    rowCount: 2,
                    columns: testColumns(more: 0),
                    itemExtent: 30,
                    contextMenuBuilder: _contextMenuBuilder,
                  ),
                ),
              ),
            );

        await pumpTable(tester, buildOuter(outerMenu: true, expanded: true));
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: const Offset(100, 130));
        await _settleContextMenu(tester);
        expect(calls, ['disableContextMenu']);
        expect(BrowserContextMenu.enabled, isFalse);

        // Outer clears its context menu while inner still needs it disabled.
        await pumpTable(tester, buildOuter(outerMenu: false, expanded: true));
        await _settleContextMenu(tester);
        expect(calls, ['disableContextMenu']);
        expect(BrowserContextMenu.enabled, isFalse);

        // Collapsing unmounts inner -> last holder gone -> re-enables.
        await pumpTable(tester, buildOuter(outerMenu: false, expanded: false));
        await _settleContextMenu(tester);
        expect(calls, ['disableContextMenu', 'enableContextMenu']);
        expect(BrowserContextMenu.enabled, isTrue);
      },
    );

    testWidgets(
      'sibling tables disable BrowserContextMenu when hovered and re-enable '
      'when leaving or unmounting',
      (tester) async {
        final calls = _installContextMenuChannel(tester);

        Widget sibling({required Key key, bool hasMenu = true}) => Expanded(
          key: key,
          child: MzTable.builder(
            rowCount: 3,
            columns: testColumns(more: 0),
            itemExtent: 36,
            contextMenuBuilder: hasMenu ? _contextMenuBuilder : null,
          ),
        );

        await pumpTable(
          tester,
          Column(
            children: [
              sibling(key: const ValueKey('a')),
              sibling(key: const ValueKey('b')),
            ],
          ),
        );
        await _settleContextMenu(tester);
        expect(calls, isEmpty);
        expect(BrowserContextMenu.enabled, isTrue);

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        // Hover sibling A (top half).
        await mouse.addPointer(location: const Offset(100, 60));
        await _settleContextMenu(tester);
        expect(BrowserContextMenu.enabled, isFalse);

        // Move to sibling B (bottom half) -> stays disabled.
        await mouse.moveTo(const Offset(100, 260));
        await _settleContextMenu(tester);
        expect(BrowserContextMenu.enabled, isFalse);

        // Sibling B clears its menu -> re-enables.
        await pumpTable(
          tester,
          Column(
            children: [
              sibling(key: const ValueKey('a')),
              sibling(key: const ValueKey('b'), hasMenu: false),
            ],
          ),
        );
        await _settleContextMenu(tester);
        expect(BrowserContextMenu.enabled, isTrue);

        await tester.pumpWidget(const SizedBox.shrink());
        await _settleContextMenu(tester);
        expect(BrowserContextMenu.enabled, isTrue);
      },
    );

    testWidgets(
      'opening MzTableContextMenu keeps BrowserContextMenu disabled despite '
      'overlay barrier occluding the table, and restores on close or dispose',
      (tester) async {
        final calls = _installContextMenuChannel(tester);
        expect(BrowserContextMenu.enabled, isTrue);
        await pumpTable(
          tester,
          Padding(
            padding: const EdgeInsets.only(top: 60),
            child: MzTable.builder(
              rowCount: 5,
              rowKey: (i) => i,
              columns: testColumns(more: 1),
              itemExtent: 36,
              contextMenuBuilder: _contextMenuBuilder,
              contextMenuAnimationStyle: AnimationStyle.noAnimation,
            ),
          ),
        );
        await _settleContextMenu(tester);
        expect(BrowserContextMenu.enabled, isTrue);

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: const Offset(100, 130));
        await _settleContextMenu(tester);
        expect(calls, ['disableContextMenu']);
        expect(BrowserContextMenu.enabled, isFalse);

        // Right-click a row to open MzTableContextMenu (opaque barrier covers
        // RenderMzTableNode and triggers onPointerExit).
        await tester.tapAt(
          const Offset(100, 130),
          buttons: kSecondaryMouseButton,
          kind: PointerDeviceKind.mouse,
        );
        await _settleContextMenu(tester);
        expect(find.text('Inspect'), findsOneWidget);

        // Moving the mouse over the barrier / outside the table while the menu
        // is open must keep BrowserContextMenu disabled.
        await mouse.moveTo(const Offset(10, 10));
        await _settleContextMenu(tester);
        expect(BrowserContextMenu.enabled, isFalse);
        expect(calls, ['disableContextMenu']);

        // Dismissing the menu while the pointer is outside the table restores
        // BrowserContextMenu.
        await tester.tapAt(const Offset(10, 10));
        await _settleContextMenu(tester);
        expect(find.text('Inspect'), findsNothing);
        expect(BrowserContextMenu.enabled, isTrue);

        // Open again and dispose the table while open -> cleanly restores.
        await mouse.moveTo(const Offset(100, 130));
        await _settleContextMenu(tester);
        await tester.tapAt(
          const Offset(100, 130),
          buttons: kSecondaryMouseButton,
          kind: PointerDeviceKind.mouse,
        );
        await _settleContextMenu(tester);
        expect(find.text('Inspect'), findsOneWidget);
        expect(BrowserContextMenu.enabled, isFalse);

        await tester.pumpWidget(const SizedBox.shrink());
        await _settleContextMenu(tester);
        expect(BrowserContextMenu.enabled, isTrue);
      },
    );
  });

  group('Real browser DOM EditableText autofillHints & host cleanup', () {
    testWidgets(
      'cell text editor and filter box use autofillHints: null and leave zero '
      'leaked <form>/<input> elements in flt-text-editing-host across '
      'open/close/unmount cycles',
      (tester) async {
        final values = [for (var i = 0; i < 6; i++) 'a$i'];
        final controller = MzTableController();
        addTearDown(controller.dispose);

        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: values.length,
            rowKey: (row) => row,
            columns: [
              MzColumn(
                id: 'a',
                title: 'A',
                width: const MzColumnWidth.fixed(140),
                text: (row) => values[row],
                editor: textEditor,
              ),
              MzColumn(
                id: 'b',
                title: 'B',
                width: const MzColumnWidth.fixed(140),
                text: (row) => 'b$row',
              ),
            ],
            itemExtent: editRowHeight,
            controller: controller,
            navigation: const MzTableNavigation.cells(),
            filtering: MzTableFiltering(onChanged: (_) {}),
            editing: MzTableEditing(
              onEdit: (event) {
                if (event is MzCellEditEnd && !event.cancelled) {
                  values[event.row] = '${event.value}';
                }
              },
            ),
          ),
        );

        final cellEditable = find.descendant(
          of: find.byType(MzCellTextEditor),
          matching: find.byType(EditableText),
        );

        // Verify filter box EditableText widgets set autofillHints: null.
        final filterEditables = tester.widgetList<EditableText>(
          find.byType(EditableText),
        );
        expect(filterEditables, isNotEmpty);
        for (final editable in filterEditables) {
          expect(editable.autofillHints, isNull);
        }

        // Open, type, commit, and cancel across multiple cycles.
        for (var cycle = 0; cycle < 4; cycle++) {
          await tapCell(tester, cycle, 'a');
          await sendKey(tester, LogicalKeyboardKey.f2);
          expect(cellEditable, findsOneWidget);
          expect(
            tester.widget<EditableText>(cellEditable).autofillHints,
            isNull,
          );

          await tester.enterText(cellEditable, 'edited_$cycle');
          await tester.pump();
          if (cycle.isEven) {
            await submitEditor(tester);
            expect(values[cycle], 'edited_$cycle');
          } else {
            await sendKey(tester, LogicalKeyboardKey.escape);
            expect(values[cycle], 'a$cycle');
          }
          expect(cellEditable, findsNothing);
        }

        // Unmount the table and settle the browser DOM.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();

        expect(
          _domCount('flt-text-editing-host form'),
          0,
          reason: 'no <form> elements should leak in flt-text-editing-host',
        );
        expect(
          _domCount('flt-text-editing-host input'),
          0,
          reason: 'no <input> elements should leak in flt-text-editing-host',
        );
      },
    );
  });

  group('Web keyboard, IME, semantics, clipboard, and focus edge cases', () {
    testWidgets('on web with semantics enabled, hidden table IME connection is '
        'suppressed while printable keys and F2 still open the cell editor', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      try {
        final values = [for (var i = 0; i < 6; i++) 'a$i'];
        final controller = MzTableController();
        addTearDown(controller.dispose);
        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: values.length,
            rowKey: (row) => row,
            columns: [
              MzColumn(
                id: 'a',
                title: 'A',
                width: const MzColumnWidth.fixed(120),
                text: (row) => values[row],
                editor: textEditor,
              ),
              MzColumn(
                id: 'b',
                title: 'B',
                width: const MzColumnWidth.fixed(120),
                text: (row) => 'b$row',
              ),
            ],
            itemExtent: editRowHeight,
            controller: controller,
            navigation: const MzTableNavigation.cells(),
            editing: MzTableEditing(
              onEdit: (event) {
                if (event is MzCellEditEnd && !event.cancelled) {
                  values[event.row] = '${event.value}';
                }
              },
            ),
          ),
        );

        await tapCell(tester, 1, 'a');
        expect(SemanticsBinding.instance.semanticsEnabled, isTrue);
        expect(
          tester.testTextInput.hasAnyClients,
          isFalse,
          reason:
              'web screen readers keep DOM focus on the cell semantics node',
        );

        // Explicit F2 opens the cell editor and commits cleanly.
        await sendKey(tester, LogicalKeyboardKey.f2);
        expect(editorField, findsOneWidget);
        await typeInEditor(tester, 'web_val');
        await submitEditor(tester);
        expect(editorField, findsNothing);
        expect(values[1], 'web_val');

        // Pressing Enter also opens the editor and Escape cancels.
        await sendKey(tester, LogicalKeyboardKey.enter);
        expect(editorField, findsOneWidget);
        await sendKey(tester, LogicalKeyboardKey.escape);
        expect(editorField, findsNothing);
      } finally {
        semantics.dispose();
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets(
      'web focus transfer: Tab enters table and advances cells, Escape from '
      'editor returns focus to table, and Ctrl+Tab leaves table to next widget',
      (tester) async {
        final controller = MzTableController();
        final beforeFocus = FocusNode(debugLabel: 'before-table-focus');
        final tableFocus = FocusNode(debugLabel: 'web-table-focus');
        final afterFocus = FocusNode(debugLabel: 'after-table-focus');
        addTearDown(controller.dispose);
        addTearDown(beforeFocus.dispose);
        addTearDown(tableFocus.dispose);
        addTearDown(afterFocus.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Column(
              children: [
                Focus(
                  focusNode: beforeFocus,
                  child: const SizedBox(height: 10, width: 100),
                ),
                Expanded(
                  child: MzTable.builder(
                    rowCount: 4,
                    rowKey: (r) => r,
                    columns: editColumns,
                    itemExtent: editRowHeight,
                    controller: controller,
                    focusNode: tableFocus,
                    navigation: const MzTableNavigation.cells(),
                    editing: MzTableEditing(onEdit: (_) {}),
                  ),
                ),
                Focus(
                  focusNode: afterFocus,
                  child: const SizedBox(height: 10, width: 100),
                ),
              ],
            ),
          ),
        );

        beforeFocus.requestFocus();
        await tester.pump();
        expect(beforeFocus.hasPrimaryFocus, isTrue);

        // Tab enters at the table's single Tab stop.
        await sendKey(tester, LogicalKeyboardKey.tab);
        expect(tableFocus.hasPrimaryFocus, isTrue);

        // ArrowDown focuses (0, a), Tab advances to (0, b).
        await sendKey(tester, LogicalKeyboardKey.arrowDown);
        expect(controller.cursor.value?.column, 'a');
        await sendKey(tester, LogicalKeyboardKey.tab);
        expect(controller.cursor.value?.column, 'b');

        // Open editor and cancel -> primary focus returns to table node.
        await sendKey(tester, LogicalKeyboardKey.f2);
        expect(editorField, findsOneWidget);
        await sendKey(tester, LogicalKeyboardKey.escape);
        expect(editorField, findsNothing);
        expect(tableFocus.hasPrimaryFocus, isTrue);

        // Ctrl+Tab leaves the cell-navigation table to the next widget.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(afterFocus.hasPrimaryFocus, isTrue);
      },
    );

    testWidgets(
      'web keyboard navigation, context menu key, and clipboard copy/paste '
      'work end-to-end and restore table focus',
      (tester) async {
        final clip = TestClipboard()..install(tester);
        _installContextMenuChannel(tester);
        final controller = MzTableController();
        final focusNode = FocusNode(debugLabel: 'web-table');
        addTearDown(controller.dispose);
        addTearDown(focusNode.dispose);

        final data = [
          for (var r = 0; r < 5; r++) {'a': 'A$r', 'b': 'B$r'},
        ];
        final pasted = <MzCellPaste>[];
        var menuOpened = false;

        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: data.length,
            rowKey: (r) => r,
            columns: [
              MzColumn(
                id: 'a',
                title: 'A',
                width: const MzColumnWidth.fixed(120),
                text: (r) => data[r]['a']!,
                editor: textEditor,
              ),
              MzColumn(
                id: 'b',
                title: 'B',
                width: const MzColumnWidth.fixed(120),
                text: (r) => data[r]['b']!,
                editor: textEditor,
              ),
            ],
            itemExtent: editRowHeight,
            controller: controller,
            focusNode: focusNode,
            navigation: const MzTableNavigation.cells(),
            clipboard: MzTableClipboard(
              onPaste: (paste) {
                pasted.add(paste);
                for (var dr = 0; dr < paste.values.length; dr++) {
                  final r = paste.row + dr;
                  if (r < data.length && paste.values[dr].isNotEmpty) {
                    data[r][paste.column as String] = paste.values[dr].first;
                  }
                }
              },
            ),
            editing: MzTableEditing(onEdit: (_) {}),
            contextMenuBuilder: (context, details) {
              menuOpened = true;
              return _contextMenuBuilder(context, details);
            },
          ),
        );

        await tapCell(tester, 0, 'a');
        expect(focusNode.hasFocus, isTrue);
        expect(controller.cursor.value?.row, 0);
        expect(controller.cursor.value?.column, 'a');

        // Copy cell (0, a) -> 'A0'.
        final primaryModifier = defaultTargetPlatform == TargetPlatform.macOS
            ? LogicalKeyboardKey.metaLeft
            : LogicalKeyboardKey.controlLeft;
        await tester.sendKeyDownEvent(primaryModifier);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
        await tester.sendKeyUpEvent(primaryModifier);
        await tester.pump();
        expect(clip.text, 'A0');

        // Move down to (1, a) and paste.
        await sendKey(tester, LogicalKeyboardKey.arrowDown);
        expect(controller.cursor.value?.row, 1);
        await tester.sendKeyDownEvent(primaryModifier);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
        await tester.sendKeyUpEvent(primaryModifier);
        await tester.pump();
        expect(pasted, hasLength(1));
        expect(data[1]['a'], 'A0');

        // Open context menu via Shift+F10, then Escape returns focus to table.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.f10);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pumpAndSettle();
        expect(menuOpened, isTrue);
        expect(find.text('Inspect'), findsOneWidget);

        await sendKey(tester, LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('Inspect'), findsNothing);
        expect(focusNode.hasFocus, isTrue);
      },
    );

    testWidgets(
      'on web with semantics enabled and iOS platform, navigation and header '
      'sort skip duplicate iOS VoiceOver announcements',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          final announcements = <Object?>[];
          tester.binding.defaultBinaryMessenger
              .setMockDecodedMessageHandler<dynamic>(
                SystemChannels.accessibility,
                (message) async {
                  if (message is Map && message['type'] == 'announce') {
                    announcements.add(message);
                  }
                  return null;
                },
              );
          addTearDown(() {
            tester.binding.defaultBinaryMessenger
                .setMockDecodedMessageHandler<dynamic>(
                  SystemChannels.accessibility,
                  null,
                );
          });

          var keys = const <MzSortKey>[];
          await pumpTable(
            tester,
            StatefulBuilder(
              builder: (context, setState) => MzTable.builder(
                rowCount: 4,
                rowKey: (i) => i,
                columns: [
                  MzColumn(
                    id: 'name',
                    title: 'Name',
                    width: const MzColumnWidth.fixed(120),
                    text: (i) => 'Item $i',
                  ),
                ],
                itemExtent: editRowHeight,
                navigation: const MzTableNavigation.cells(),
                sorting: MzTableSorting(
                  sortKeys: keys,
                  onSort: (change) => setState(() => keys = change.keys),
                ),
              ),
            ),
          );

          await tapCell(tester, 0, 'name');
          await sendKey(tester, LogicalKeyboardKey.arrowDown);
          await sendKey(tester, LogicalKeyboardKey.arrowUp);
          await sendKey(tester, LogicalKeyboardKey.arrowUp); // header
          await sendKey(tester, LogicalKeyboardKey.enter); // sort header
          expect(keys, hasLength(1));
          expect(
            announcements,
            isEmpty,
            reason: 'kIsWeb skips iOS-only SemanticsService.sendAnnouncement',
          );
        } finally {
          semantics.dispose();
        }
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );
  });
}
