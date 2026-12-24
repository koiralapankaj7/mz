import 'dart:math';

import 'package:test/test.dart';

/// Expects that work costs about as much [inOnePiece] as [inSmallPieces].
///
/// For work that calls nothing a test can count in, such as a walk through a
/// list of the package's own objects; else count the calls instead.
///
/// Both do the same amount of work, so their times are equal when the work
/// grows with its amount only. Work that grows with the square of its amount
/// takes as many times longer in one piece as there are small pieces; use a few
/// hundred of them. As the times are only compared with each other, the speed
/// of the machine cancels out. A busy machine can interrupt either of them, and
/// a pause in the small pieces would hide a difference, so the shortest of
/// three rounds counts for both.
void expectLinear({
  required void Function() inOnePiece,
  required void Function() inSmallPieces,
}) {
  // One more tick of a clock that counts milliseconds, as on the web.
  int micros(void Function() work) {
    final watch = Stopwatch()..start();
    work();
    return watch.elapsedMicroseconds + 1000;
  }

  inSmallPieces();
  final whole = <int>[];
  final pieces = <int>[];
  for (var round = 0; round < 3; round++) {
    whole.add(micros(inOnePiece));
    pieces.add(micros(inSmallPieces));
  }
  expect(
    whole.reduce(min) / pieces.reduce(min),
    lessThanOrEqualTo(10),
    reason: 'microseconds in one piece $whole, in small pieces $pieces',
  );
}
