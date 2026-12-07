// Ported 1:1 from the legacy test/legacy/editing/mz_deferred_editor_test.dart
// (blueprint 2.9: the deferred editor is reused as it is).

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RendererBinding, SemanticsNode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

Widget _cell(
  TextEditingController controller, {
  FocusNode? focusNode,
  bool enabled = true,
  List<bool>? log,
}) => SizedBox(
  width: 120,
  height: 40,
  child: MzDeferredEditor(
    focusNode: focusNode,
    enabled: enabled,
    onEditingChanged: log?.add,
    display: (_) => Text(controller.text),
    editor: (_, node) => TextField(controller: controller, focusNode: node),
  ),
);

FocusNode _editorNode(WidgetTester tester) =>
    tester.widget<TextField>(find.byType(TextField)).focusNode!;

Widget _host(List<Widget> cells) => MaterialApp(
  home: Material(child: Column(children: cells)),
);

void main() {
  testWidgets('mounts the editor only after a tap and focuses it', (
    tester,
  ) async {
    final controller = TextEditingController(text: 'a');
    addTearDown(controller.dispose);
    final log = <bool>[];
    await tester.pumpWidget(_host([_cell(controller, log: log)]));
    expect(find.byType(TextField), findsNothing);
    expect(find.text('a'), findsOneWidget);

    await tester.tap(find.text('a'));
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);
    expect(log, [true]);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.focusNode!.hasPrimaryFocus, isTrue);
    expect(tester.testTextInput.hasAnyClients, isTrue);

    tester.testTextInput.enterText('ab');
    await tester.pump();
    expect(controller.text, 'ab');
  });

  testWidgets('a tap anywhere in the cell activates it', (tester) async {
    final controller = TextEditingController(text: 'a');
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host([_cell(controller)]));
    await tester.tapAt(
      tester.getTopLeft(find.byType(MzDeferredEditor)) + const Offset(110, 5),
    );
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('tab traversal activates cells and returns the display', (
    tester,
  ) async {
    final first = TextEditingController(text: 'x');
    final second = TextEditingController(text: 'y');
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    final firstLog = <bool>[];
    await tester.pumpWidget(
      _host([_cell(first, log: firstLog), _cell(second)]),
    );
    await tester.tap(find.text('x'));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.pump();

    expect(find.byType(TextField), findsOneWidget);
    expect(firstLog, [true, false]);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller, same(second));
    expect(field.focusNode!.hasPrimaryFocus, isTrue);
    expect(find.text('x'), findsOneWidget);
  });

  testWidgets('unfocusing the editor restores the display', (tester) async {
    final controller = TextEditingController(text: 'a');
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host([_cell(controller)]));
    await tester.tap(find.text('a'));
    await tester.pump();
    tester.testTextInput.enterText('edited');
    await tester.pump();
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pump();
    expect(find.byType(TextField), findsNothing);
    expect(find.text('edited'), findsOneWidget);
  });

  testWidgets('a drag does not activate the cell', (tester) async {
    final controller = TextEditingController(text: 'a');
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host([_cell(controller)]));
    await tester.drag(find.text('a'), const Offset(0, 40));
    await tester.pump();
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('a disabled cell neither activates nor takes focus', (
    tester,
  ) async {
    final controller = TextEditingController(text: 'a');
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host([_cell(controller, enabled: false)]));
    await tester.tap(find.text('a'));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(find.byType(TextField), findsNothing);
    expect(FocusManager.instance.primaryFocus, isA<FocusScopeNode>());
  });

  testWidgets('uses and keeps a caller-owned focus node', (tester) async {
    final controller = TextEditingController(text: 'a');
    final node = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(node.dispose);
    await tester.pumpWidget(_host([_cell(controller, focusNode: node)]));
    await tester.tap(find.text('a'));
    await tester.pump();
    // The cell's node has the focus; its editor's child node the primary.
    expect(node.hasFocus, isTrue);
    expect(_editorNode(tester).parent, same(node));
    expect(_editorNode(tester).hasPrimaryFocus, isTrue);
    await tester.pumpWidget(_host([]));
    // Still usable: disposing it in tearDown would throw if already disposed.
    expect(node.hasFocus, isFalse);
  });

  testWidgets('swapping the focus node while editing keeps editing', (
    tester,
  ) async {
    final controller = TextEditingController(text: 'a');
    final node = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(node.dispose);
    await tester.pumpWidget(_host([_cell(controller)]));
    await tester.tap(find.text('a'));
    await tester.pump();
    await tester.pumpWidget(_host([_cell(controller, focusNode: node)]));
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);
    expect(node.hasFocus, isTrue);
    expect(_editorNode(tester).hasPrimaryFocus, isTrue);
  });

  testWidgets('requesting focus on the node activates the editor', (
    tester,
  ) async {
    final controller = TextEditingController(text: 'a');
    final node = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(node.dispose);
    final log = <bool>[];
    await tester.pumpWidget(
      _host([_cell(controller, focusNode: node, log: log)]),
    );
    final changes = <bool>[];
    node
      ..addListener(() => changes.add(node.hasFocus))
      ..requestFocus();
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);
    expect(_editorNode(tester).hasPrimaryFocus, isTrue);
    // The cell's node never lost the focus on the way to its editor.
    expect(changes, everyElement(isTrue));
    expect(node.hasFocus, isTrue);
    expect(log, [true]);
    expect(tester.testTextInput.hasAnyClients, isTrue);
    tester.testTextInput.enterText('typed');
    await tester.pump();
    expect(controller.text, 'typed');
  });

  testWidgets('focus given back to the cell while editing goes on to the '
      'editor', (tester) async {
    final controller = TextEditingController(text: 'a');
    final node = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(node.dispose);
    final log = <bool>[];
    await tester.pumpWidget(
      _host([_cell(controller, focusNode: node, log: log)]),
    );
    await tester.tap(find.text('a'));
    await tester.pump();
    node.requestFocus();
    await tester.pump();
    expect(_editorNode(tester).hasPrimaryFocus, isTrue);
    expect(log, [true]);
  });

  testWidgets('shift-tab moves from an editor to the previous cell', (
    tester,
  ) async {
    final first = TextEditingController(text: 'x');
    final second = TextEditingController(text: 'y');
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    await tester.pumpWidget(_host([_cell(first), _cell(second)]));
    await tester.tap(find.text('y'));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    await tester.pump();
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller, same(first));
    expect(field.focusNode!.hasPrimaryFocus, isTrue);
  });

  // The web engine replaces the DOM element of a semantics node whose role
  // changes without first moving DOM focus off it, so focus falls to the page
  // body and the framework parks focus on the root scope. The editor's text
  // field must therefore leave with a semantics node of its own instead of
  // turning the row's node back into the display.
  testWidgets('the text field leaves with its own semantics node', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final first = TextEditingController(text: 'x');
    final second = TextEditingController(text: 'y');
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    // Rows are semantics containers, as in lists.
    await tester.pumpWidget(
      _host([
        Semantics(container: true, child: _cell(first)),
        Semantics(container: true, child: _cell(second)),
      ]),
    );
    await tester.tap(find.text('x'));
    await tester.pump();
    final fieldNode = tester.getSemantics(find.byType(EditableText));
    expect(fieldNode.flagsCollection.isTextField, isTrue);
    final fieldId = fieldNode.id;

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller,
      same(second),
    );

    final reused = <SemanticsNode>[];
    bool visit(SemanticsNode node) {
      if (node.id == fieldId) reused.add(node);
      node.visitChildren(visit);
      return true;
    }

    var root = tester.getSemantics(find.byType(Column));
    while (root.parent != null) {
      root = root.parent!;
    }
    visit(root);
    expect(reused, isEmpty);
    semantics.dispose();
  });

  testWidgets('disabling the cell while editing unmounts the editor', (
    tester,
  ) async {
    final controller = TextEditingController(text: 'a');
    addTearDown(controller.dispose);
    final log = <bool>[];
    await tester.pumpWidget(_host([_cell(controller, log: log)]));
    await tester.tap(find.text('a'));
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);

    await tester.pumpWidget(
      _host([_cell(controller, log: log, enabled: false)]),
    );
    await tester.pump();
    expect(find.byType(TextField), findsNothing);
    expect(find.text('a'), findsOneWidget);
    expect(log, [true, false]);
  });

  testWidgets('only a primary-button click starts editing', (tester) async {
    final controller = TextEditingController(text: 'a');
    addTearDown(controller.dispose);
    final log = <bool>[];
    await tester.pumpWidget(_host([_cell(controller, log: log)]));
    for (final buttons in [kSecondaryMouseButton, kMiddleMouseButton]) {
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('a')),
        kind: PointerDeviceKind.mouse,
        buttons: buttons,
      );
      await gesture.up();
      await tester.pump();
      await tester.pump();
      expect(find.byType(TextField), findsNothing, reason: 'buttons $buttons');
    }
    expect(log, isEmpty);

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('a')),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.up();
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);
    expect(log, [true]);
  });

  testWidgets('an idle cell holds one focus node', (tester) async {
    final controller = TextEditingController(text: 'a');
    addTearDown(controller.dispose);
    var created = 0;
    void count(ObjectEvent event) {
      if (event is ObjectCreated && event.object is FocusNode) created++;
    }

    FlutterMemoryAllocations.instance.addListener(count);
    addTearDown(() => FlutterMemoryAllocations.instance.removeListener(count));
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: [
            for (var i = 0; i < 10; i++)
              SizedBox(
                height: 20,
                child: MzDeferredEditor(
                  display: (_) => Text('$i'),
                  editor: (_, node) => EditableText(
                    controller: controller,
                    focusNode: node,
                    style: const TextStyle(),
                    cursorColor: const Color(0xff000000),
                    backgroundCursorColor: const Color(0xff000000),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    expect(created, 10);

    // The first edit makes what the editor needs.
    await tester.tap(find.text('3'));
    await tester.pump();
    expect(find.byType(EditableText), findsOneWidget);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isTrue,
    );
  });

  test('describes itself', () {
    final editor = MzDeferredEditor(
      enabled: false,
      display: (_) => const SizedBox(),
      editor: (_, _) => const SizedBox(),
    );
    expect(editor.toStringDeep(), contains('disabled'));
  });

  // From legacy/text/mz_text_coverage_test.dart, which tested the
  // deferred editor beside a Text.
  group('MzDeferredEditor (from the text coverage test)', () {
    Widget host(TextEditingController controller, {MouseCursor? cursor}) =>
        MaterialApp(
          home: Material(
            child: Column(
              children: [
                SizedBox(
                  width: 120,
                  height: 40,
                  child: MzDeferredEditor(
                    mouseCursor: cursor,
                    display: (_) => Text(controller.text),
                    editor: (_, node) =>
                        TextField(controller: controller, focusNode: node),
                  ),
                ),
              ],
            ),
          ),
        );

    testWidgets('a cancelled pointer does not enter editing', (tester) async {
      final controller = TextEditingController(text: 'a');
      addTearDown(controller.dispose);
      await tester.pumpWidget(host(controller));
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('a')),
      );
      await gesture.cancel();
      await tester.pump();
      expect(find.byType(TextField), findsNothing);
      expect(find.text('a'), findsOneWidget);

      // The cell still activates on a later, completed tap.
      await tester.tap(find.text('a'));
      await tester.pump();
      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets('a mouse cursor wraps the display in a mouse region', (
      tester,
    ) async {
      final controller = TextEditingController(text: 'a');
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        host(controller, cursor: SystemMouseCursors.text),
      );
      final region = find.descendant(
        of: find.byType(MzDeferredEditor),
        matching: find.byType(MouseRegion),
      );
      expect(region, findsOneWidget);
      expect(
        tester.widget<MouseRegion>(region).cursor,
        SystemMouseCursors.text,
      );

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: tester.getCenter(find.text('a')));
      await tester.pump();
      expect(
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
        SystemMouseCursors.text,
      );
    });

    testWidgets('no mouse region is inserted without a cursor', (tester) async {
      final controller = TextEditingController(text: 'a');
      addTearDown(controller.dispose);
      await tester.pumpWidget(host(controller));
      expect(
        find.descendant(
          of: find.byType(MzDeferredEditor),
          matching: find.byType(MouseRegion),
        ),
        findsNothing,
      );
    });
  });

  group('regressions & coverage', () {
    testWidgets('pre-focused node enters editing in initState, swapping to a '
        'focused node enters editing, and debugFillProperties reports fields', (
      tester,
    ) async {
      final controller = TextEditingController(text: 'a');
      final node1 = FocusNode(debugLabel: 'pre-focused');
      final node2 = FocusNode(debugLabel: 'unfocused');
      addTearDown(controller.dispose);
      addTearDown(node1.dispose);
      addTearDown(node2.dispose);
      // Mount node1 inside a Focus widget and focus it first, then mount
      // MzDeferredEditor reusing a focused node.
      var showDeferred = false;
      var active = node1;
      late StateSetter rebuild;
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                if (!showDeferred) {
                  return Focus(focusNode: node1, child: const SizedBox());
                }
                return MzDeferredEditor(
                  focusNode: active,
                  mouseCursor: SystemMouseCursors.text,
                  display: (context) => const Text('view'),
                  editor: (context, node) =>
                      TextField(controller: controller, focusNode: node),
                );
              },
            ),
          ),
        ),
      );
      node1.requestFocus();
      await tester.pump();
      expect(node1.hasFocus, isTrue);

      rebuild(() => showDeferred = true);
      await tester.pump();
      expect(find.byType(TextField), findsOneWidget);
      final desc = tester
          .widget<MzDeferredEditor>(find.byType(MzDeferredEditor))
          .toString();
      expect(desc, contains('has display'));
      expect(desc, contains('mouseCursor:'));

      // Swap to unfocused node2 while editing keeps editing; blur then swap
      // back to focused node1 enters editing again.
      rebuild(() => active = node2);
      await tester.pump();
      expect(find.byType(TextField), findsOneWidget);
      final stateDesc = tester.state(find.byType(MzDeferredEditor)).toString();
      expect(stateDesc, contains('editing'));

      // Exit editing via unfocus, focus attached node3 outside, then swap.
      node2.unfocus();
      await tester.pump();
      expect(find.byType(TextField), findsNothing);
      final node3 = FocusNode();
      addTearDown(node3.dispose);
      var showSiblingNode3 = true;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return Column(
                  children: [
                    if (showSiblingNode3)
                      Focus(
                        focusNode: node3,
                        child: const SizedBox(height: 10),
                      ),
                    MzDeferredEditor(
                      focusNode: active,
                      display: (context) => const Text('view'),
                      editor: (context, node) =>
                          TextField(controller: controller, focusNode: node),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      );
      node3.requestFocus();
      await tester.pump();
      expect(node3.hasFocus, isTrue);
      rebuild(() {
        showSiblingNode3 = false;
        active = node3;
      });
      await tester.pump();
      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets('unmounting while editing emits onEditingChanged(false)', (
      tester,
    ) async {
      final controller = TextEditingController(text: 'a');
      addTearDown(controller.dispose);
      final log = <bool>[];
      await tester.pumpWidget(_host([_cell(controller, log: log)]));
      await tester.tap(find.text('a'));
      await tester.pump();
      expect(log, [true]);
      // Unmount while still editing.
      await tester.pumpWidget(_host([]));
      await tester.pump();
      expect(log, [true, false]);
    });

    testWidgets('pressing Escape exits editing and restores the display', (
      tester,
    ) async {
      final controller = TextEditingController(text: 'a');
      addTearDown(controller.dispose);
      final log = <bool>[];
      await tester.pumpWidget(_host([_cell(controller, log: log)]));
      await tester.tap(find.text('a'));
      await tester.pump();
      expect(find.byType(TextField), findsOneWidget);
      expect(log, [true]);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byType(TextField), findsNothing);
      expect(find.text('a'), findsOneWidget);
      expect(log, [true, false]);
    });

    testWidgets(
      'unmounting while editing does not crash when parent calls setState in '
      'onEditingChanged',
      (tester) async {
        final controller = TextEditingController(text: 'a');
        addTearDown(controller.dispose);
        var showEditor = true;
        var parentEditing = false;
        late StateSetter rebuild;
        await tester.pumpWidget(
          MaterialApp(
            home: Material(
              child: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return Column(
                    children: [
                      Text('editing:$parentEditing'),
                      if (showEditor)
                        SizedBox(
                          width: 120,
                          height: 40,
                          child: MzDeferredEditor(
                            onEditingChanged: (v) =>
                                setState(() => parentEditing = v),
                            display: (_) => Text(controller.text),
                            editor: (_, node) => TextField(
                              controller: controller,
                              focusNode: node,
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
        await tester.tap(find.text('a'));
        await tester.pump();
        expect(parentEditing, isTrue);
        expect(find.text('editing:true'), findsOneWidget);

        // Unmount MzDeferredEditor while editing; parent's setState in
        // onEditingChanged(false) must not throw during dispose.
        rebuild(() => showEditor = false);
        await tester.pump();
        expect(tester.takeException(), isNull);
        await tester.pump();
        expect(parentEditing, isFalse);
        expect(find.text('editing:false'), findsOneWidget);
      },
    );
  });
}
