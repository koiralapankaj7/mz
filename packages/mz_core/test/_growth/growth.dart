import 'package:test/test.dart';

/// Expects that work costs about as much [inOnePiece] as [inSmallPieces].
///
/// Both do the same amount of work, so their times are equal when the work
/// grows with its amount only. Work that grows with the square of its amount
/// takes as many times longer in one piece as there are small pieces; use at
/// least a few hundred of them. As the times are only compared with each other,
/// the speed of the machine cancels out. The shortest of three alternating runs
/// counts, because a busy machine can only add time.
void expectLinear({
  required void Function() inOnePiece,
  required void Function() inSmallPieces,
  String? reason,
}) {
  int micros(void Function() work) {
    final watch = Stopwatch()..start();
    work();
    return watch.elapsedMicroseconds;
  }

  micros(inSmallPieces);
  var whole = micros(inOnePiece);
  var pieces = micros(inSmallPieces);
  for (var i = 0; i < 2; i++) {
    final nextWhole = micros(inOnePiece);
    final nextPieces = micros(inSmallPieces);
    if (nextWhole < whole) whole = nextWhole;
    if (nextPieces < pieces) pieces = nextPieces;
  }
  expect(whole / pieces, lessThan(20), reason: reason);
}
