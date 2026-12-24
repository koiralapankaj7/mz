import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';

void main() {
  const escape = LogicalKeyboardKey.escape;

  /// What the focused widget heard of the keys, and clears it.
  Future<List<Type> Function()> pumpFocused(WidgetTester tester) async {
    final heard = <Type>[];
    await tester.pumpWidget(
      Focus(
        autofocus: true,
        onKeyEvent: (_, event) {
          heard.add(event.runtimeType);
          return KeyEventResult.ignored;
        },
        child: const SizedBox(),
      ),
    );
    await tester.pump();
    return () {
      final events = [...heard];
      heard.clear();
      return events;
    };
  }

  testWidgets('a press that is taken is kept from the focused widget until '
      'the key goes up', (tester) async {
    final heard = await pumpFocused(tester);
    var calls = 0;
    late final MzEscapeHandler handler;
    handler = MzEscapeHandler(() {
      calls++;
      handler.stop();
      return true;
    });
    handler
      ..start()
      ..start();
    await tester.sendKeyDownEvent(escape);
    await tester.sendKeyRepeatEvent(escape);
    await tester.sendKeyRepeatEvent(escape);
    await tester.sendKeyUpEvent(escape);
    expect(calls, 1);
    expect(heard(), isEmpty);

    await tester.sendKeyEvent(escape);
    expect(calls, 1);
    expect(heard(), [KeyDownEvent, KeyUpEvent]);
  });

  testWidgets('a press that is not taken and other keys go on', (tester) async {
    final heard = await pumpFocused(tester);
    var calls = 0;
    final handler = MzEscapeHandler(() {
      calls++;
      return false;
    })..start();
    addTearDown(handler.stop);
    await tester.sendKeyDownEvent(escape);
    await tester.sendKeyRepeatEvent(escape);
    await tester.sendKeyUpEvent(escape);
    expect(calls, 1);
    expect(heard(), [KeyDownEvent, KeyRepeatEvent, KeyUpEvent]);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(calls, 1);
    expect(heard(), [KeyDownEvent, KeyUpEvent]);
  });

  testWidgets('a key that was down before goes on until the next press', (
    tester,
  ) async {
    final heard = await pumpFocused(tester);
    var calls = 0;
    final handler = MzEscapeHandler(() {
      calls++;
      return true;
    });
    addTearDown(handler.stop);
    await tester.sendKeyDownEvent(escape);
    handler.start();
    await tester.sendKeyRepeatEvent(escape);
    await tester.sendKeyUpEvent(escape);
    expect(calls, 0);
    expect(heard(), [KeyDownEvent, KeyRepeatEvent, KeyUpEvent]);

    await tester.sendKeyEvent(escape);
    expect(calls, 1);
    expect(heard(), isEmpty);
  });

  testWidgets('hears the key also when nothing has the focus', (tester) async {
    await tester.pumpWidget(const SizedBox());
    FocusManager.instance.rootScope.unfocus();
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, isNull);
    var calls = 0;
    final handler = MzEscapeHandler(() {
      calls++;
      return true;
    })..start();
    expect(await tester.sendKeyEvent(escape), isTrue);
    expect(calls, 1);
    handler.stop();
    expect(await tester.sendKeyEvent(escape), isFalse);
    expect(calls, 1);
  });
}
