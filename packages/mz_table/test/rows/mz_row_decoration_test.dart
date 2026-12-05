// MzRowDecoration and its scopes as values: rows compare them to decide
// whether to repaint, and theme animations interpolate them.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import '../support/value_semantics.dart';

const _red = Color(0xffff0000);
const _blue = Color(0xff0000ff);

/// [value], known only at run time (so a constructor call is not const).
int _late(int value) => value;

void main() {
  group('MzRowDecorationScope', () {
    test('scopes compare by kind and range', () {
      expect(
        const MzRowDecorationScope.full(),
        const MzRowDecorationScope.full(),
      );
      expect(
        const MzRowDecorationScope.full(),
        isNot(const MzRowDecorationScope.bodyOnly()),
      );
      expect(
        const MzRowDecorationScope.bodyOnly().hashCode,
        isNot(const MzRowDecorationScope.full().hashCode),
      );
      // Built at run time, so not canonical constants.
      final start = _late(1);
      expectValueSemantics(
        MzRowDecorationScope.cellRange(start: start, end: 3),
        MzRowDecorationScope.cellRange(start: start, end: 3),
        changed: {
          'start': MzRowDecorationScope.cellRange(start: start - 1, end: 3),
          'end': MzRowDecorationScope.cellRange(start: start, end: 4),
          'kind': const MzRowDecorationScope.bodyOnly(),
        },
      );
    });

    test('scopes describe themselves', () {
      expect(
        const MzRowDecorationScope.full().toString(),
        'MzRowDecorationScope.full()',
      );
      expect(
        const MzRowDecorationScope.bodyOnly().toString(),
        'MzRowDecorationScope.bodyOnly()',
      );
      expect(
        const MzRowDecorationScope.cellRange(start: 1, end: 2).toString(),
        'MzRowDecorationScope.cellRange(1, 2)',
      );
    });

    test('a range must not run backwards', () {
      expect(
        () => MzRowDecorationScope.cellRange(start: 3, end: _late(1)),
        throwsAssertionError,
      );
    });
  });

  group('MzRowDecoration', () {
    const base = MzRowDecoration(
      color: _red,
      border: Border(bottom: BorderSide()),
      borderRadius: BorderRadius.all(Radius.circular(4)),
      scope: MzRowDecorationScope.bodyOnly(),
      blendMode: BlendMode.multiply,
    );

    test('copyWith replaces one field and compares by value', () {
      expectValueSemantics(
        base,
        base.copyWith(),
        changed: {
          'color': base.copyWith(color: _blue),
          'gradient': base.copyWith(
            gradient: const LinearGradient(colors: [_red, _blue]),
          ),
          'border': base.copyWith(border: const Border(top: BorderSide())),
          'borderRadius': base.copyWith(borderRadius: BorderRadius.zero),
          'scope': base.copyWith(scope: const MzRowDecorationScope.full()),
          'blendMode': base.copyWith(blendMode: BlendMode.srcOver),
        },
      );
    });

    test('hasPaint needs a fill or a border', () {
      expect(const MzRowDecoration().hasPaint, isFalse);
      expect(
        const MzRowDecoration(
          borderRadius: BorderRadius.zero,
          blendMode: BlendMode.multiply,
        ).hasPaint,
        isFalse,
      );
      expect(const MzRowDecoration(color: _red).hasPaint, isTrue);
      expect(
        const MzRowDecoration(gradient: LinearGradient(colors: [_red, _blue]))
            .hasPaint,
        isTrue,
      );
      expect(const MzRowDecoration(border: Border()).hasPaint, isTrue);
    });

    test('a lerp between two decorations blends the fill and the border, '
        'and switches scope and blend mode halfway', () {
      const other = MzRowDecoration(
        color: _blue,
        border: Border(bottom: BorderSide(width: 3)),
      );
      final early = MzRowDecoration.lerp(base, other, 0.25)!;
      expect(early.color, Color.lerp(_red, _blue, 0.25));
      expect((early.border! as Border).bottom.width, 1.5);
      expect(early.scope, const MzRowDecorationScope.bodyOnly());
      expect(early.blendMode, BlendMode.multiply);
      final late = MzRowDecoration.lerp(base, other, 0.75)!;
      expect(late.scope, const MzRowDecorationScope.full());
      expect(late.blendMode, isNull);
      expect(late.borderRadius, BorderRadius.circular(1));
    });

    test('a lerp from nothing fades the decoration in, keeping its shape', () {
      const gradient = MzRowDecoration(
        gradient: LinearGradient(colors: [_red, _blue]),
        scope: MzRowDecorationScope.bodyOnly(),
      );
      final mid = MzRowDecoration.lerp(null, gradient, 0.5)!;
      expect(mid.color, isNull);
      expect(mid.gradient!.colors.first.a, closeTo(0.5, 0.01));
      expect(mid.scope, const MzRowDecorationScope.bodyOnly());
      final border = MzRowDecoration.lerp(null, base, 0.5)!;
      expect((border.border! as Border).bottom.width, 0.5);
      expect(border.borderRadius, base.borderRadius);
      expect(border.blendMode, BlendMode.multiply);
      expect(MzRowDecoration.lerp(null, null, 0.5), isNull);
    });

    test('describes its set fields only', () {
      final text = base.toDiagnosticsNode().toStringDeep();
      expect(text, contains('color'));
      expect(text, contains('blendMode'));
      expect(
        const MzRowDecoration().toDiagnosticsNode().toStringDeep(),
        isNot(contains('color')),
      );
      // MzScopeBodyOnly & lerp(a, null, t) coverage (non-const hits ctor).
      const makeBodyOnly = MzScopeBodyOnly.new;
      expect(makeBodyOnly(), const MzRowDecorationScope.bodyOnly());
      expect(MzRowDecoration.lerp(base, null, 0.5)?.color, isNotNull);
    });
  });
}
