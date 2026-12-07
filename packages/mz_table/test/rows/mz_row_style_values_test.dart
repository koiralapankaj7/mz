// MzRowStyle as a value: MzTableStyle.row makes one per row, and a row
// rebuilds only when its style changes, so equality and copyWith decide
// what repaints.

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import '../support/value_semantics.dart';

const _red = MzRowDecoration(color: Color(0xffff0000));
const _blue = MzRowDecoration(color: Color(0xff0000ff));

void _enter(PointerEnterEvent _) {}
void _exit(PointerExitEvent _) {}

void main() {
  const style = MzRowStyle(
    decoration: WidgetStatePropertyAll(_red),
    overlay: WidgetStateProperty.fromMap({WidgetState.hovered: _blue}),
    textStyle: WidgetStatePropertyAll(TextStyle(fontSize: 12)),
    cursor: SystemMouseCursors.click,
    padding: EdgeInsets.all(2),
    onEnter: _enter,
    onExit: _exit,
  );

  test('a row style is enabled and not highlighted by default', () {
    const plain = MzRowStyle();
    expect(plain.enabled, isTrue);
    expect(plain.highlighted, isFalse);
    expect(plain.decoration, isNull);
    expect(plain.overlay, isNull);
    expect(plain.textStyle, isNull);
    expect(plain.padding, isNull);
    expect(plain.cursor, isNull);
    expect(plain.onEnter, isNull);
    expect(plain.onExit, isNull);
  });

  test('copyWith replaces one field and compares by value', () {
    expectValueSemantics(
      style,
      style.copyWith(cursor: SystemMouseCursors.click),
      changed: {
        'decoration': style.copyWith(
          decoration: const WidgetStatePropertyAll(_blue),
        ),
        'overlay': style.copyWith(
          overlay: const WidgetStateProperty.fromMap({
            WidgetState.selected: _blue,
          }),
        ),
        'textStyle': style.copyWith(
          textStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 13)),
        ),
        'cursor': style.copyWith(cursor: SystemMouseCursors.text),
        'padding': style.copyWith(padding: EdgeInsets.zero),
        'onEnter': style.copyWith(onEnter: (_) {}),
        'onExit': style.copyWith(onExit: (_) {}),
        'enabled': style.copyWith(enabled: false),
        'highlighted': style.copyWith(highlighted: true),
      },
    );
  });

  test('a row style describes its set fields only', () {
    final text = style
        .copyWith(enabled: false, highlighted: true)
        .toDiagnosticsNode()
        .toStringDeep();
    for (final name in [
      'decoration',
      'overlay',
      'textStyle',
      'cursor',
      'padding',
      'disabled',
      'highlighted',
    ]) {
      expect(text, contains(name));
    }
    final plain = const MzRowStyle().toDiagnosticsNode().toStringDeep();
    expect(plain, isNot(contains('decoration')));
    expect(plain, isNot(contains('disabled')));
  });
}
