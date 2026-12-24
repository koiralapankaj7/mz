import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// Paints the last child of a branch, 200 wide and 40 high.
void Function(Canvas) _lastChild(
  MzTreeGuides guides, {
  TextDirection textDirection = TextDirection.ltr,
}) => (canvas) {
  const infos = [
    MzTreeItemInfo(hasChildren: true, expanded: true),
    MzTreeItemInfo(depth: 1, isLastSibling: true),
  ];
  final painter = MzTreeGuideRowPainter()
    ..start(
      guides,
      first: 1,
      last: 1,
      itemCount: 2,
      treeInfoAt: (i) => infos[i],
      indent: 20,
      textDirection: textDirection,
    )
    ..moveTo(1, infos[1]);
  addTearDown(painter.dispose);
  painter.paint(canvas, const Rect.fromLTWH(0, 0, 200, 40));
};

void main() {
  test('the stem of a last child ends at its arm', () {
    expect(
      _lastChild(const MzTreeGuides.solid(indent: 20)),
      paints
        ..line(p1: const Offset(10, 0), p2: const Offset(10, 20))
        ..line(p1: const Offset(10, 20), p2: const Offset(20, 20)),
    );
  });

  test('right to left the row is mirrored', () {
    expect(
      _lastChild(
        const MzTreeGuides.solid(indent: 20),
        textDirection: TextDirection.rtl,
      ),
      paints
        ..line(p1: const Offset(190, 0), p2: const Offset(190, 20))
        ..line(p1: const Offset(190, 20), p2: const Offset(180, 20)),
    );
  });

  test('a rounded elbow is one path from the stem to the arm', () {
    expect(
      _lastChild(const MzTreeGuides.rounded(indent: 20)),
      paints..path(
        includes: const [Offset(10, 1)],
        excludes: const [Offset(10, 30), Offset(150, 20)],
      ),
    );
  });
}
