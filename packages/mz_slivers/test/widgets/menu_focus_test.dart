import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// A page with a focused button and a menu of [entries] over it.
class _Page {
  _Page(this.entries, {this.shortcuts, this.node, this.autofocus = true});

  final List<Widget> entries;
  final Map<ShortcutActivator, Intent>? shortcuts;
  final FocusScopeNode? node;
  final bool autofocus;

  final ValueNotifier<bool> isOpen = ValueNotifier(false);

  Future<FocusNode> open(WidgetTester tester) async {
    addTearDown(isOpen.dispose);
    await tester.pumpWidget(
      MaterialApp(
        shortcuts: shortcuts,
        home: Material(
          child: Stack(
            children: [
              TextButton(
                autofocus: true,
                onPressed: () {},
                child: const Text('page'),
              ),
              ValueListenableBuilder(
                valueListenable: isOpen,
                builder: (context, isOpen, _) => isOpen
                    ? MzMenuFocus(
                        node: node,
                        autofocus: autofocus,
                        child: Column(children: entries),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    final before = primaryFocus!;
    isOpen.value = true;
    await tester.pump();
    await tester.pump();
    return before;
  }
}

Widget _entry(String name, {bool autofocus = false}) => TextButton(
  autofocus: autofocus,
  onPressed: () {},
  child: Text(name),
);

bool _hasFocus(WidgetTester tester, String name) =>
    Focus.of(tester.element(find.text(name))).hasPrimaryFocus;

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
}

void main() {
  testWidgets('takes the focus as it opens and gives it back', (tester) async {
    final page = _Page([_entry('a'), _entry('b')]);
    final before = await page.open(tester);
    expect(before.hasFocus, isFalse);
    await _press(tester, LogicalKeyboardKey.tab);
    expect(_hasFocus(tester, 'a'), isTrue);
    await _press(tester, LogicalKeyboardKey.tab);
    expect(_hasFocus(tester, 'b'), isTrue);
    page.isOpen.value = false;
    await tester.pump();
    await tester.pump();
    expect(before.hasPrimaryFocus, isTrue);
  });

  testWidgets('an entry with autofocus has the focus at once', (tester) async {
    await _Page([_entry('a'), _entry('b', autofocus: true)]).open(tester);
    expect(_hasFocus(tester, 'b'), isTrue);
  });

  testWidgets('leaves the focus where it is without autofocus', (tester) async {
    final node = FocusScopeNode();
    addTearDown(node.dispose);
    final page = _Page([_entry('a')], node: node, autofocus: false);
    final before = await page.open(tester);
    expect(before.hasPrimaryFocus, isTrue);
    node.requestFocus();
    await tester.pump();
    expect(node.hasPrimaryFocus, isTrue);
  });

  testWidgets('the arrow keys move through it where they scroll the page', (
    tester,
  ) async {
    // As WidgetsApp binds them on the web.
    await _Page(
      [_entry('a'), _entry('b')],
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.arrowDown): ScrollIntent(
          direction: AxisDirection.down,
        ),
        SingleActivator(LogicalKeyboardKey.arrowUp): ScrollIntent(
          direction: AxisDirection.up,
        ),
      },
    ).open(tester);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(_hasFocus(tester, 'a'), isTrue);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(_hasFocus(tester, 'b'), isTrue);
    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(_hasFocus(tester, 'a'), isTrue);
  });

  testWidgets('the arrow keys move the caret of a text field in it', (
    tester,
  ) async {
    final text = TextEditingController(text: 'name');
    addTearDown(text.dispose);
    await _Page([
      _entry('a'),
      TextField(controller: text, autofocus: true),
    ]).open(tester);
    text.selection = const TextSelection.collapsed(offset: 4);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    expect(text.selection.baseOffset, 3);
  });
}
