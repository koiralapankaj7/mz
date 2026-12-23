import 'package:test/test.dart';

/// Expects that work costs about as much [inOnePiece] as [inSmallPieces].
///
/// Both do the same amount of work, so their times are equal when the work
/// grows with its amount only. Work that grows with the square of its amount
/// takes as many times longer in one piece as there are small pieces; use a few
/// hundred of them. As the times are only compared with each other, the speed
/// of the machine cancels out. A busy machine can interrupt a round, so only
/// three rounds in a row with too large a difference count.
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
  final ratios = <double>[];
  do {
    ratios.add(micros(inOnePiece) / micros(inSmallPieces));
  } while (ratios.last > 10 && ratios.length < 3);
  expect(ratios.last, lessThanOrEqualTo(10), reason: 'ratios $ratios');
}
