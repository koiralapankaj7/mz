@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:ui_web' as ui_web;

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

/// Temporarily enables real Chrome `<flt-semantics-host>` DOM emission for the
/// duration of a `testWidgets` call (restoring `TestEnvironment.flutterTester`
/// on tearDown).
void _enableWebSemanticsDom(WidgetTester tester) {
  final prev = ui_web.TestEnvironment.instance;
  final prevStrategy = FocusManager.instance.highlightStrategy;
  // Prevent SemanticsBinding from allocating a permanent process-lifetime
  // SemanticsHandle when EngineSemantics flips
  // platformDispatcher.semanticsEnabled to true; the test manages semantics
  // lifetime explicitly via ensureSemantics.
  tester.platformDispatcher.semanticsEnabledTestValue = false;
  // Keep highlightMode steady while Flutter Web's route default-focus sends
  // SemanticsAction.focus synchronously during flushSemantics.
  FocusManager.instance.highlightStrategy =
      FocusHighlightStrategy.alwaysTraditional;
  ui_web.TestEnvironment.setUp(
    const ui_web.TestEnvironment(
      ignorePlatformMessages: true,
      forceTestFonts: true,
      disableFontFallbacks: true,
      defaultToTestUrlStrategy: true,
    ),
  );
  addTearDown(() {
    FocusManager.instance.highlightStrategy = prevStrategy;
    ui_web.TestEnvironment.setUp(prev);
  });
}

/// Queries DOM elements matching [selector] in the real browser document.
int _domCount(String selector) {
  final doc = globalContext['document']! as JSObject;
  final nodes = doc.callMethod<JSObject>(
    'querySelectorAll'.toJS,
    selector.toJS,
  );
  return (nodes['length']! as JSNumber).toDartInt;
}

/// Returns `(ariaLabel, textContent)` for the first DOM element matching
/// [selector], or `null` when none exists.
({String? ariaLabel, String text})? _domText(String selector) {
  final doc = globalContext['document']! as JSObject;
  final el = doc.callMethod<JSAny?>('querySelector'.toJS, selector.toJS);
  if (el == null || el.isUndefinedOrNull) return null;
  final obj = el as JSObject;
  final aria = obj.callMethod<JSAny?>('getAttribute'.toJS, 'aria-label'.toJS);
  final text = obj['textContent'];
  return (
    ariaLabel: aria.isUndefinedOrNull ? null : (aria! as JSString).toDart,
    text: text.isUndefinedOrNull ? '' : (text! as JSString).toDart,
  );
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
            gestures: MzTableGestures(onRowSecondaryTap: (_) => .forwarded),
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
              ? MzTableGestures(onRowSecondaryTap: (_) => .forwarded)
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
                    data[r][paste.column as String] = paste.values[dr].first!;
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

  group('Chrome DOM semantics', () {
    testWidgets('inline edit commit preserves painted cell text in DOM', (
      tester,
    ) async {
      _enableWebSemanticsDom(tester);
      final semantics = tester.ensureSemantics();
      try {
        final rows = ['Initial Title', 'Second Row'];

        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) => MzTableSemantics(
              scopeId: 'web-edit',
              resolver: MzTableSemanticsResolver.identifiers(
                (t) => switch (t) {
                  MzTableCellTarget(:final rowKey, :final columnId) =>
                    'cell.$rowKey.$columnId',
                  MzTableCellEditorTarget(:final rowKey, :final columnId) =>
                    'editor.$rowKey.$columnId',
                  _ => null,
                },
              ),
              child: MzTable.builder(
                rowCount: rows.length,
                rowKey: (i) => 'r$i',
                itemExtent: editRowHeight,
                navigation: const MzTableNavigation.cells(),
                editing: MzTableEditing(
                  onEdit: (event) {
                    if (event case MzCellEditEnd(
                      cancelled: false,
                      :final row,
                      :final value,
                    )) {
                      setState(() => rows[row] = value! as String);
                    }
                  },
                ),
                columns: [
                  MzColumn(
                    id: 'title',
                    title: 'Title',
                    width: const MzColumnWidth.fixed(220),
                    text: (i) => rows[i],
                    editor: textEditor,
                  ),
                ],
              ),
            ),
          ),
        );

        const cellSelector = '[flt-semantics-identifier="cell.r0.title"]';
        final before = _domText(cellSelector);
        expect(before, isNotNull);
        expect(
          '${before!.ariaLabel ?? ''} ${before.text}',
          contains('Initial Title'),
        );

        // Open inline editor via cell tap + F2.
        await tapCell(tester, 0, 'title');
        await sendKey(tester, LogicalKeyboardKey.f2);
        final editorFinder = find.descendant(
          of: find.byType(MzCellTextEditor),
          matching: find.byType(EditableText),
        );
        expect(editorFinder, findsOneWidget);
        expect(_domCount('[flt-semantics-identifier="editor.r0.title"]'), 1);

        // Enter new text and commit via submitEditor (Enter).
        await tester.enterText(editorFinder, 'Committed Title');
        await tester.pump();
        await submitEditor(tester);
        await tester.pumpAndSettle();

        final after = _domText(cellSelector);
        expect(after, isNotNull);
        expect(
          '${after!.ariaLabel ?? ''} ${after.text}',
          contains('Committed Title'),
          reason:
              'after commit: ariaLabel=${after.ariaLabel}, text=${after.text}',
        );

        // Open again and cancel via Escape -> DOM text must remain intact!
        await tapCell(tester, 0, 'title');
        await sendKey(tester, LogicalKeyboardKey.f2);
        await sendKey(tester, LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        final afterCancel = _domText(cellSelector);
        expect(afterCancel, isNotNull);
        expect(
          '${afterCancel!.ariaLabel ?? ''} ${afterCancel.text}',
          contains('Committed Title'),
        );
      } finally {
        semantics.dispose();
      }
    });

    testWidgets(
      'identifier-only updates propagate to Chrome flt-semantics-identifier '
      'DOM attributes without remounting stateful cells',
      (tester) async {
        _enableWebSemanticsDom(tester);
        final semantics = tester.ensureSemantics();
        try {
          var rootId = 'dom.root.v1';
          var rowId = 'dom.row.v1';
          var cellId = 'dom.cell.v1';
          var cbId = 'dom.cb.v1';
          var selectAllId = 'dom.selectall.v1';
          var mounts = 0;

          Widget buildTree() => MzTableSemantics(
            resolver: MzTableSemanticsResolver.identifiers(
              (t) => switch (t) {
                MzTableRootTarget() => rootId,
                MzTableRowTarget() => rowId,
                MzTableCellTarget(:final columnId) =>
                  columnId == 'name' ? cellId : null,
                MzTableRowCheckboxTarget() => cbId,
                MzTableHeaderCheckboxTarget() => selectAllId,
                _ => null,
              },
            ),
            child: MzTable.builder(
              rowCount: 1,
              rowKey: (_) => 'r0',
              itemExtent: editRowHeight,
              selection: MzTableSelection.rows(
                selected: MzSelectedRows.none,
                onChanged: (_) {},
                checkboxColumn: const MzCheckboxColumn(),
              ),
              columns: [
                MzColumn(id: 'name', title: 'Name', text: (_) => 'Alice'),
                MzColumn(
                  id: 'stateful',
                  title: 'Stateful',
                  cellBuilder: (_, _) => _WebStatefulCell(
                    key: const ValueKey('web-stateful'),
                    onInit: () => mounts++,
                  ),
                ),
              ],
            ),
          );

          await pumpTable(tester, buildTree());
          expect(_domCount('[flt-semantics-identifier="dom.root.v1"]'), 1);
          expect(_domCount('[flt-semantics-identifier="dom.row.v1"]'), 1);
          expect(_domCount('[flt-semantics-identifier="dom.cell.v1"]'), 1);
          expect(_domCount('[flt-semantics-identifier="dom.cb.v1"]'), 1);
          expect(_domCount('[flt-semantics-identifier="dom.selectall.v1"]'), 1);
          expect(mounts, 1);

          // Update ONLY identifiers across all 5 node types.
          rootId = 'dom.root.v2';
          rowId = 'dom.row.v2';
          cellId = 'dom.cell.v2';
          cbId = 'dom.cb.v2';
          selectAllId = 'dom.selectall.v2';
          await pumpTable(tester, buildTree());

          expect(_domCount('[flt-semantics-identifier="dom.root.v2"]'), 1);
          expect(_domCount('[flt-semantics-identifier="dom.root.v1"]'), 0);
          expect(_domCount('[flt-semantics-identifier="dom.row.v2"]'), 1);
          expect(_domCount('[flt-semantics-identifier="dom.row.v1"]'), 0);
          expect(_domCount('[flt-semantics-identifier="dom.cell.v2"]'), 1);
          expect(_domCount('[flt-semantics-identifier="dom.cell.v1"]'), 0);
          expect(_domCount('[flt-semantics-identifier="dom.cb.v2"]'), 1);
          expect(_domCount('[flt-semantics-identifier="dom.cb.v1"]'), 0);
          expect(_domCount('[flt-semantics-identifier="dom.selectall.v2"]'), 1);
          expect(_domCount('[flt-semantics-identifier="dom.selectall.v1"]'), 0);
          expect(mounts, 1);
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets(
      'resize sliders emit non-empty aria-label, collapsible group header is '
      'not duplicated, and empty band fillers emit no columnheader in DOM',
      (tester) async {
        _enableWebSemanticsDom(tester);
        final semantics = tester.ensureSemantics();
        try {
          await pumpApp(
            tester,
            MzTable.builder(
              rowCount: 1,
              columns: [
                MzColumn(
                  id: 'key',
                  title: 'Key',
                  width: const MzColumnWidth.resizable(120),
                  text: (_) => 'K1',
                ),
                MzColumnGroup(
                  id: 'sched',
                  label: 'Schedule & Cost',
                  collapsible: true,
                  children: [
                    MzColumn(
                      id: 'due',
                      title: 'Due',
                      width: const MzColumnWidth.resizable(120),
                      text: (_) => 'May 1',
                    ),
                    MzColumn(
                      id: 'budget',
                      title: 'Budget',
                      width: const MzColumnWidth.fixed(120),
                      text: (_) => r'$10',
                    ),
                  ],
                ),
              ],
              header: MzTableHeader(onFoldChanged: (_) {}),
              columnResizing: MzColumnResizing(onResize: (_) {}),
            ),
            size: const Size(600, 300),
          );

          // Resize sliders' host <flt-semantics> must emit non-empty aria-label
          // naming their column (Flutter Web's SemanticIncrementable places
          // aria-label on the parent <flt-semantics> element wrapping the
          // <input type="range" role="slider">).
          final doc = globalContext['document']! as JSObject;
          final sliders = doc.callMethod<JSObject>(
            'querySelectorAll'.toJS,
            'input[type="range"]'.toJS,
          );
          final sliderCount = (sliders['length']! as JSNumber).toDartInt;
          expect(sliderCount, 2);
          final sliderLabels = <String>[];
          for (var i = 0; i < sliderCount; i++) {
            final input = sliders.callMethod<JSObject>('item'.toJS, i.toJS);
            final host = input['parentElement']! as JSObject;
            final aria = host.callMethod<JSAny?>(
              'getAttribute'.toJS,
              'aria-label'.toJS,
            );
            final label = aria.isUndefinedOrNull
                ? ''
                : (aria! as JSString).toDart;
            expect(label, isNotEmpty);
            sliderLabels.add(label);
          }
          expect(
            sliderLabels,
            unorderedEquals([
              'Alt+Left or Alt+Right resizes Key',
              'Alt+Left or Alt+Right resizes Due',
            ]),
          );

          // 1 band group header ('Schedule & Cost') + 3 leaf headers = 4;
          // no silent empty band filler columnheader above 'Key'.
          final headers = doc.callMethod<JSObject>(
            'querySelectorAll'.toJS,
            '[role="columnheader"]'.toJS,
          );
          final headerCount = (headers['length']! as JSNumber).toDartInt;
          expect(headerCount, 4);

          // Collapsible group header speaks 'Schedule & Cost' once, not twice.
          final bandHeader = headers.callMethod<JSObject>('item'.toJS, 0.toJS);
          final bandText = (bandHeader['textContent']! as JSString).toDart;
          expect(bandText.trim(), 'Schedule & Cost');
          final bandButtons = bandHeader.callMethod<JSObject>(
            'querySelectorAll'.toJS,
            '[role="button"]'.toJS,
          );
          expect((bandButtons['length']! as JSNumber).toDartInt, 1);
          final bandButton = bandButtons.callMethod<JSObject>(
            'item'.toJS,
            0.toJS,
          );
          expect(
            (bandButton['textContent']! as JSString).toDart.trim(),
            'Schedule & Cost',
          );
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets(
      'resize handle flt-semantics-identifier, aria-label, and slider value '
      'attributes survive TabBarView return warps',
      (tester) async {
        _enableWebSemanticsDom(tester);
        final semantics = tester.ensureSemantics();
        try {
          final tabController = TabController(length: 3, vsync: tester);
          addTearDown(tabController.dispose);

          const columnIds = ['c0', 'c1', 'c2', 'c3', 'c4', 'c5'];
          Widget buildTable() => MzTableSemantics(
            scopeId: 'warp',
            resolver: MzTableSemanticsResolver.identifiers(
              (target) => switch (target) {
                MzTableHeaderResizeTarget(:final columnId) =>
                  'resize.handle.$columnId',
                _ => null,
              },
            ),
            child: MzTable.builder(
              rowCount: 2,
              rowKey: (i) => 'r$i',
              columns: [
                for (final id in columnIds)
                  MzColumn(
                    id: id,
                    title: 'Col $id',
                    width: const MzColumnWidth.resizable(110),
                    text: (row) => '$id-$row',
                  ),
              ],
              columnResizing: MzColumnResizing(onResize: (_) {}),
            ),
          );

          await pumpApp(
            tester,
            TabBarView(
              controller: tabController,
              children: [
                buildTable(),
                const Placeholder(),
                const Placeholder(),
              ],
            ),
            size: const Size(800, 400),
          );

          void expectAllResizeHandlesInDom(String phase) {
            final doc = globalContext['document']! as JSObject;
            final sliders = doc.callMethod<JSObject>(
              'querySelectorAll'.toJS,
              'input[type="range"][role="slider"]'.toJS,
            );
            expect(
              (sliders['length']! as JSNumber).toDartInt,
              columnIds.length,
              reason: '$phase: expected ${columnIds.length} slider inputs',
            );
            final foundIds = <String>[];
            for (var i = 0; i < columnIds.length; i++) {
              final input = sliders.callMethod<JSObject>('item'.toJS, i.toJS);
              final valueText = input.callMethod<JSAny?>(
                'getAttribute'.toJS,
                'aria-valuetext'.toJS,
              );
              expect(
                valueText.isUndefinedOrNull
                    ? ''
                    : (valueText! as JSString).toDart,
                isNotEmpty,
                reason: '$phase: slider $i missing aria-valuetext',
              );
              final valueMin = input.callMethod<JSAny?>(
                'getAttribute'.toJS,
                'aria-valuemin'.toJS,
              );
              final valueMax = input.callMethod<JSAny?>(
                'getAttribute'.toJS,
                'aria-valuemax'.toJS,
              );
              expect(
                valueMin.isUndefinedOrNull
                    ? ''
                    : (valueMin! as JSString).toDart,
                isNotEmpty,
                reason: '$phase: slider $i missing aria-valuemin',
              );
              expect(
                valueMax.isUndefinedOrNull
                    ? ''
                    : (valueMax! as JSString).toDart,
                isNotEmpty,
                reason: '$phase: slider $i missing aria-valuemax',
              );
              final host = input['parentElement']! as JSObject;
              final aria = host.callMethod<JSAny?>(
                'getAttribute'.toJS,
                'aria-label'.toJS,
              );
              expect(
                aria.isUndefinedOrNull ? '' : (aria! as JSString).toDart,
                isNotEmpty,
                reason: '$phase: slider $i host missing aria-label',
              );
              final idAttr = host.callMethod<JSAny?>(
                'getAttribute'.toJS,
                'flt-semantics-identifier'.toJS,
              );
              if (!idAttr.isUndefinedOrNull) {
                foundIds.add((idAttr! as JSString).toDart);
              }
            }
            expect(
              foundIds,
              unorderedEquals([
                for (final id in columnIds) 'resize.handle.$id',
              ]),
              reason: '$phase: all resize handle identifiers must survive',
            );
          }

          expectAllResizeHandlesInDom('initial Tab 1');

          // Tab 1 -> Tab 2 -> Tab 1.
          tabController.animateTo(1);
          await tester.pumpAndSettle();
          expect(_domCount('[flt-semantics-identifier^="resize.handle."]'), 0);

          tabController.animateTo(0);
          await tester.pumpAndSettle();
          expectAllResizeHandlesInDom('after Tab 1 -> Tab 2 -> Tab 1');

          // Tab 1 -> Tab 3 -> Tab 1 (multi-tab jump warp).
          tabController.animateTo(2);
          await tester.pumpAndSettle();
          expect(_domCount('[flt-semantics-identifier^="resize.handle."]'), 0);

          tabController.animateTo(0);
          await tester.pumpAndSettle();
          expectAllResizeHandlesInDom('after Tab 1 -> Tab 3 -> Tab 1');
        } finally {
          semantics.dispose();
        }
      },
    );
  });
}

class _WebStatefulCell extends StatefulWidget {
  const _WebStatefulCell({required this.onInit, super.key});
  final VoidCallback onInit;

  @override
  State<_WebStatefulCell> createState() => _WebStatefulCellState();
}

class _WebStatefulCellState extends State<_WebStatefulCell> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) => const Text('Keep');
}
