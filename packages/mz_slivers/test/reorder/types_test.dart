// Tests for lib/src/reorder/types.dart:
// MzDropEdge enum, MzReorderTarget value class, MzDropIndicator
// hierarchy (Line + Highlight presets, plus custom subclasses), and
// MzReorderSemanticEvent enum.

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// A simple [Canvas] mock that records every `drawRect` call so paint
/// outputs can be asserted without going through the picture recorder.
/// Stores the colour as a packed ARGB int — Flutter's `Color ==` has
/// float-precision sRGB pitfalls that make literal-equal colours
/// occasionally compare not-equal; comparing ARGB ints is stable.
class _RecordingCanvas implements Canvas {
  final List<({Rect rect, int argb})> rects = [];
  final List<({RRect rrect, int argb, PaintingStyle style, double strokeWidth})>
  rrects = [];

  @override
  void drawRect(Rect rect, Paint paint) {
    rects.add((rect: rect, argb: paint.color.toARGB32()));
  }

  @override
  void drawRRect(RRect rrect, Paint paint) {
    rrects.add((
      rrect: rrect,
      argb: paint.color.toARGB32(),
      style: paint.style,
      strokeWidth: paint.strokeWidth,
    ));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Custom indicator used to verify that [MzDropIndicator] is openly
/// subclassable by consumers.
class _CustomIndicator extends MzDropIndicator {
  const _CustomIndicator();

  @override
  void paint(
    Canvas canvas,
    Rect itemRect,
    MzDropEdge edge,
    AxisDirection axisDirection,
  ) {
    canvas.drawRect(itemRect, Paint()..color = const Color(0xFF00FF00));
  }
}

void main() {
  group('MzDropEdge', () {
    test('exposes three members in stable order', () {
      expect(MzDropEdge.values, [
        MzDropEdge.before,
        MzDropEdge.after,
        MzDropEdge.onto,
      ]);
    });
  });

  group('MzReorderSemanticEvent', () {
    test('exposes pickup, move, drop and cancel in stable order', () {
      expect(MzReorderSemanticEvent.values, [
        MzReorderSemanticEvent.pickup,
        MzReorderSemanticEvent.move,
        MzReorderSemanticEvent.drop,
        MzReorderSemanticEvent.cancel,
      ]);
    });
  });

  group('MzReorderTarget', () {
    test('exposes the constructor arguments', () {
      const t = MzReorderTarget(targetIndex: 5, edge: MzDropEdge.after);
      expect(t.targetIndex, 5);
      expect(t.edge, MzDropEdge.after);
    });

    test('== is structural on (targetIndex, edge)', () {
      const a = MzReorderTarget(targetIndex: 3, edge: MzDropEdge.before);
      const b = MzReorderTarget(targetIndex: 3, edge: MzDropEdge.before);
      const differentIndex = MzReorderTarget(
        targetIndex: 4,
        edge: MzDropEdge.before,
      );
      const differentEdge = MzReorderTarget(
        targetIndex: 3,
        edge: MzDropEdge.after,
      );
      expect(a, equals(b));
      expect(a == differentIndex, isFalse);
      expect(a == differentEdge, isFalse);
      // Equal-by-value implies equal hashCode.
      expect(a.hashCode, b.hashCode);
    });

    test('== returns false against non-target types', () {
      const t = MzReorderTarget(targetIndex: 0, edge: MzDropEdge.before);
      // ignore: unrelated_type_equality_checks, the comparison is the case
      expect(t == 'not a target', isFalse);
    });

    test('toString includes both fields', () {
      const t = MzReorderTarget(targetIndex: 11, edge: MzDropEdge.after);
      final s = t.toString();
      expect(s, contains('11'));
      expect(s, contains('after'));
    });
  });

  group('MzLineDropIndicator', () {
    test('defaults — colour 0xFF1565C0, thickness 2', () {
      const ind = MzLineDropIndicator();
      expect(ind.color, const Color(0xFF1565C0));
      expect(ind.thickness, 2);
    });

    test('accepts overrides', () {
      const ind = MzLineDropIndicator(color: Color(0xFFAABBCC), thickness: 5);
      expect(ind.color, const Color(0xFFAABBCC));
      expect(ind.thickness, 5);
    });

    test('before edge paints at itemRect.top, centred on the line', () {
      const ind = MzLineDropIndicator(thickness: 4);
      final canvas = _RecordingCanvas();
      const rect = Rect.fromLTWH(10, 100, 200, 50);
      ind.paint(canvas, rect, MzDropEdge.before, AxisDirection.down);

      expect(canvas.rects, hasLength(1));
      final drawn = canvas.rects.single;
      // y = top - thickness/2 → 100 - 2 = 98
      expect(drawn.rect, const Rect.fromLTWH(10, 98, 200, 4));
      expect(drawn.argb, ind.color.toARGB32());
    });

    test('onto outlines the item inside its bounds', () {
      const ind = MzLineDropIndicator(thickness: 4);
      final canvas = _RecordingCanvas();
      const rect = Rect.fromLTWH(10, 100, 200, 50);
      ind.paint(canvas, rect, MzDropEdge.onto, AxisDirection.down);

      expect(canvas.rects, hasLength(1));
      expect(canvas.rects.single.rect, const Rect.fromLTRB(12, 102, 208, 148));
    });

    test('after edge paints at itemRect.bottom, centred on the line', () {
      const ind = MzLineDropIndicator(thickness: 4);
      final canvas = _RecordingCanvas();
      const rect = Rect.fromLTWH(10, 100, 200, 50);
      ind.paint(canvas, rect, MzDropEdge.after, AxisDirection.down);

      expect(canvas.rects, hasLength(1));
      final drawn = canvas.rects.single;
      // y = bottom - thickness/2 → 150 - 2 = 148
      expect(drawn.rect, const Rect.fromLTWH(10, 148, 200, 4));
      expect(drawn.argb, ind.color.toARGB32());
    });

    test('a horizontal list gets a vertical line on the drop edge', () {
      const ind = MzLineDropIndicator(thickness: 4);
      const rect = Rect.fromLTWH(120, 0, 60, 600);
      final after = _RecordingCanvas();
      ind.paint(after, rect, MzDropEdge.after, AxisDirection.right);
      // x = right - thickness/2 → 180 - 2 = 178, across the whole height.
      expect(after.rects.single.rect, const Rect.fromLTWH(178, 0, 4, 600));
      final before = _RecordingCanvas();
      ind.paint(before, rect, MzDropEdge.before, AxisDirection.right);
      expect(before.rects.single.rect, const Rect.fromLTWH(118, 0, 4, 600));
    });

    test('a list growing up puts the after edge on top', () {
      const ind = MzLineDropIndicator(thickness: 4);
      const rect = Rect.fromLTWH(0, 360, 200, 60);
      final after = _RecordingCanvas();
      ind.paint(after, rect, MzDropEdge.after, AxisDirection.up);
      expect(after.rects.single.rect, const Rect.fromLTWH(0, 358, 200, 4));
      final before = _RecordingCanvas();
      ind.paint(before, rect, MzDropEdge.before, AxisDirection.up);
      expect(before.rects.single.rect, const Rect.fromLTWH(0, 418, 200, 4));
    });

    test('a list growing left puts the before edge on the right', () {
      const ind = MzLineDropIndicator(thickness: 4);
      const rect = Rect.fromLTWH(120, 0, 60, 600);
      final before = _RecordingCanvas();
      ind.paint(before, rect, MzDropEdge.before, AxisDirection.left);
      expect(before.rects.single.rect, const Rect.fromLTWH(178, 0, 4, 600));
      final after = _RecordingCanvas();
      ind.paint(after, rect, MzDropEdge.after, AxisDirection.left);
      expect(after.rects.single.rect, const Rect.fromLTWH(118, 0, 4, 600));
    });

    test('paintAligned snaps the line to device pixels on every axis', () {
      const ind = MzLineDropIndicator();
      const rect = Rect.fromLTWH(10.3, 0, 60, 600);
      final canvas = _RecordingCanvas();
      ind.paintAligned(canvas, rect, MzDropEdge.after, AxisDirection.right, 2);
      // Two logical pixels at ratio 2 are four device pixels; the line's
      // start, 70.3 - 1 = 69.3, snaps to 69.5.
      expect(canvas.rects.single.rect, const Rect.fromLTWH(69.5, 0, 2, 600));
    });

    test('is a value', () {
      expect(
        const MzLineDropIndicator(thickness: 3),
        // ignore: prefer_const_constructors, a new instance on purpose
        MzLineDropIndicator(thickness: 3),
      );
      expect(
        const MzLineDropIndicator(thickness: 3),
        isNot(const MzLineDropIndicator(thickness: 4)),
      );
    });

    test('asserts a positive finite thickness', () {
      expect(() => MzLineDropIndicator(thickness: 0), throwsAssertionError);
      expect(() => MzLineDropIndicator(thickness: -1), throwsAssertionError);
      expect(
        () => MzLineDropIndicator(thickness: double.infinity),
        throwsAssertionError,
      );
      expect(
        () => MzLineDropIndicator(thickness: double.nan),
        throwsAssertionError,
      );
    });

    test('hashCode matches value equality and paintAligned handles onto', () {
      const a = MzLineDropIndicator(color: Color(0xFF123456), thickness: 3);
      // ignore: prefer_const_constructors, a new instance on purpose
      final b = MzLineDropIndicator(color: Color(0xFF123456), thickness: 3);
      expect(a.hashCode, b.hashCode);
      final canvas = _RecordingCanvas();
      a.paintAligned(
        canvas,
        const Rect.fromLTWH(0, 0, 100, 40),
        MzDropEdge.onto,
        AxisDirection.down,
        2,
      );
      expect(canvas.rects, hasLength(1));
    });
  });

  group('MzHighlightDropIndicator', () {
    test('default colour 0x331565C0', () {
      const ind = MzHighlightDropIndicator();
      expect(ind.color, const Color(0x331565C0));
    });

    test('accepts colour override', () {
      const ind = MzHighlightDropIndicator(color: Color(0xFF112233));
      expect(ind.color, const Color(0xFF112233));
    });

    test('paint and paintAligned fill the full itemRect, edge is ignored', () {
      const ind = MzHighlightDropIndicator();
      const rect = Rect.fromLTWH(0, 0, 80, 80);
      final aboveCanvas = _RecordingCanvas();
      final belowCanvas = _RecordingCanvas();
      ind
        ..paint(aboveCanvas, rect, MzDropEdge.before, AxisDirection.down)
        ..paintAligned(
          belowCanvas,
          rect,
          MzDropEdge.after,
          AxisDirection.down,
          2,
        );

      expect(aboveCanvas.rects, hasLength(1));
      expect(aboveCanvas.rects.single.rect, rect);
      expect(aboveCanvas.rects.single.argb, ind.color.toARGB32());
      expect(belowCanvas.rects.single.rect, rect);
      expect(belowCanvas.rects.single.argb, ind.color.toARGB32());
    });

    test('is a value', () {
      const a = MzHighlightDropIndicator(color: Color(0xFF112233));
      // ignore: prefer_const_constructors, a new instance on purpose
      final b = MzHighlightDropIndicator(color: Color(0xFF112233));
      expect(a, equals(b));
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(const MzHighlightDropIndicator()));
    });
  });

  group('MzSectionDropIndicator', () {
    test('is a value', () {
      const a = MzSectionDropIndicator(radius: 3);
      // ignore: prefer_const_constructors, a new instance on purpose
      final b = MzSectionDropIndicator(radius: 3);
      expect(a, equals(b));
      expect(a.hashCode, b.hashCode);
      expect(
        const MzSectionDropIndicator(),
        isNot(const MzSectionDropIndicator(inset: 2)),
      );
    });

    test('asserts non-negative finite sizes', () {
      expect(
        () => MzSectionDropIndicator(borderWidth: -1),
        throwsAssertionError,
      );
      expect(
        () => MzSectionDropIndicator(borderWidth: double.infinity),
        throwsAssertionError,
      );
      expect(
        () => MzSectionDropIndicator(borderWidth: double.nan),
        throwsAssertionError,
      );
      expect(() => MzSectionDropIndicator(radius: -1), throwsAssertionError);
      expect(
        () => MzSectionDropIndicator(radius: double.infinity),
        throwsAssertionError,
      );
      expect(
        () => MzSectionDropIndicator(radius: double.nan),
        throwsAssertionError,
      );
      expect(() => MzSectionDropIndicator(inset: -1), throwsAssertionError);
      expect(
        () => MzSectionDropIndicator(inset: double.infinity),
        throwsAssertionError,
      );
      expect(
        () => MzSectionDropIndicator(inset: double.nan),
        throwsAssertionError,
      );
    });

    test('paint and paintSection draw fill, border, custom radius and skip '
        'empty/transparent', () {
      const ind = MzSectionDropIndicator(
        color: Color(0x441565C0),
        borderWidth: 2,
        radius: 8,
      );
      final canvas = _RecordingCanvas();
      ind.paint(
        canvas,
        const Rect.fromLTWH(0, 0, 100, 60),
        MzDropEdge.after,
        AxisDirection.down,
      );
      expect(canvas.rrects, hasLength(2));
      expect(canvas.rrects[0].style, PaintingStyle.fill);
      expect(canvas.rrects[1].style, PaintingStyle.stroke);
      expect(canvas.rrects[1].strokeWidth, 2);

      // Custom borderRadius override.
      final custom = _RecordingCanvas();
      ind.paintSection(
        custom,
        const Rect.fromLTWH(0, 0, 100, 60),
        borderRadius: const BorderRadius.only(topLeft: Radius.circular(12)),
      );
      expect(custom.rrects, hasLength(2));
      expect(custom.rrects.first.rrect.tlRadiusX, 12);

      // Empty deflated rect draws nothing.
      final empty = _RecordingCanvas();
      ind.paintSection(empty, const Rect.fromLTWH(0, 0, 2, 2));
      expect(empty.rrects, isEmpty);

      // Transparent fill + null borderColor draws nothing.
      const invisible = MzSectionDropIndicator(
        color: Color(0x00000000),
        borderColor: null,
      );
      final none = _RecordingCanvas();
      invisible.paintSection(none, const Rect.fromLTWH(0, 0, 100, 60));
      expect(none.rrects, isEmpty);
    });
  });

  group('MzIndexRange', () {
    test('exposes unmodifiable contiguous indices in O(1)', () {
      final range = MzIndexRange(10, 4);
      expect(range.length, 4);
      expect(range[0], 10);
      expect(range[3], 13);
      expect(range.contains(10), isTrue);
      expect(range.contains(13), isTrue);
      expect(range.contains(9), isFalse);
      expect(range.contains(14), isFalse);
      // ignore: collection_methods_unrelated_type, the comparison is the case
      expect(range.contains('10'), isFalse);
      expect(() => range[4], throwsRangeError);
      expect(() => range[-1], throwsRangeError);
      expect(() => range[0] = 5, throwsUnsupportedError);
      expect(() => range.length = 2, throwsUnsupportedError);
      expect(() => MzIndexRange(-1, 2), throwsAssertionError);
      expect(() => MzIndexRange(0, -1), throwsAssertionError);
    });
  });

  group('MzReorderDrop & MzReorderEnd', () {
    test(
      'MzReorderDrop equality, hashCode, count, isInto, isNoOp, toString',
      () {
        const a = MzReorderDrop(
          fromIndex: 2,
          indices: [2, 3],
          insertIndex: 2,
          toIndex: 2,
          edge: MzDropEdge.before,
          beforeIndex: 1,
          afterIndex: 4,
          sectionIndex: 0,
        );
        const b = MzReorderDrop(
          fromIndex: 2,
          indices: [2, 3],
          insertIndex: 2,
          toIndex: 2,
          edge: MzDropEdge.before,
          beforeIndex: 1,
          afterIndex: 4,
          sectionIndex: 0,
        );
        expect(a, equals(b));
        expect(a.hashCode, b.hashCode);
        expect(a.count, 2);
        expect(a.isInto, isFalse);
        expect(a.isNoOp, isTrue);
        expect(a.toString(), contains('from: 2'));
        expect(a.toString(), isNot(contains('into:')));

        const into = MzReorderDrop(
          fromIndex: 2,
          indices: [2],
          insertIndex: 6,
          toIndex: 5,
          edge: MzDropEdge.onto,
          intoIndex: 5,
        );
        expect(into.isInto, isTrue);
        expect(into.isNoOp, isFalse);
        expect(into.toString(), contains('into: 5'));
        expect(a, isNot(equals(into)));
      },
    );

    test('MzReorderEnd equality, hashCode, dropped, toString, assert', () {
      const drop = MzReorderDrop(
        fromIndex: 1,
        indices: [1],
        insertIndex: 3,
        toIndex: 2,
        edge: MzDropEdge.after,
      );
      const dropped = MzReorderEnd(fromIndex: 1, drop: drop);
      const dropped2 = MzReorderEnd(fromIndex: 1, drop: drop);
      const inPlace = MzReorderEnd(fromIndex: 1);
      const cancelled = MzReorderEnd(fromIndex: 1, cancelled: true);
      expect(dropped, equals(dropped2));
      expect(dropped.hashCode, dropped2.hashCode);
      expect(dropped.dropped, isTrue);
      expect(inPlace.dropped, isFalse);
      expect(cancelled.dropped, isFalse);
      expect(dropped.toString(), contains('drop:'));
      expect(inPlace.toString(), contains('in place'));
      expect(cancelled.toString(), contains('cancelled'));
      expect(
        () => MzReorderEnd(fromIndex: 1, drop: drop, cancelled: true),
        throwsAssertionError,
      );
      expect(() => MzReorderEnd(fromIndex: -1), throwsAssertionError);
    });

    test('MzReorderDrop constructor assertions and empty indices guard', () {
      expect(
        () => MzReorderDrop(
          fromIndex: -1,
          indices: const [0],
          insertIndex: 0,
          toIndex: 0,
          edge: MzDropEdge.before,
        ),
        throwsAssertionError,
      );
      expect(
        () => MzReorderDrop(
          fromIndex: 0,
          indices: const [0],
          insertIndex: -1,
          toIndex: 0,
          edge: MzDropEdge.before,
        ),
        throwsAssertionError,
      );
      expect(
        () => MzReorderDrop(
          fromIndex: 0,
          indices: const [0],
          insertIndex: 0,
          toIndex: -1,
          edge: MzDropEdge.before,
        ),
        throwsAssertionError,
      );
      expect(
        () => MzReorderDrop(
          fromIndex: 0,
          indices: const [0],
          insertIndex: 1,
          toIndex: 0,
          edge: MzDropEdge.after,
          intoIndex: 1,
        ),
        throwsAssertionError,
      );
      expect(
        () => MzReorderDrop(
          fromIndex: 0,
          indices: const [0],
          insertIndex: 1,
          toIndex: 0,
          edge: MzDropEdge.onto,
        ),
        throwsAssertionError,
      );
      const empty = MzReorderDrop(
        fromIndex: 0,
        indices: [],
        insertIndex: 0,
        toIndex: 0,
        edge: MzDropEdge.before,
      );
      expect(empty.isNoOp, isFalse);
    });
  });

  group('MzReorderTarget', () {
    test('asserts a non-negative index', () {
      expect(
        () => MzReorderTarget(targetIndex: -1, edge: MzDropEdge.before),
        throwsAssertionError,
      );
    });
  });

  group('MzDropIndicator subclassing', () {
    test('consumer subclasses are accepted as MzDropIndicator', () {
      const MzDropIndicator ind = _CustomIndicator();
      final canvas = _RecordingCanvas();
      const rect = Rect.fromLTWH(0, 0, 10, 10);
      ind.paint(canvas, rect, MzDropEdge.before, AxisDirection.down);
      expect(canvas.rects, hasLength(1));
      expect(canvas.rects.single.argb, 0xFF00FF00);
    });
  });
}
