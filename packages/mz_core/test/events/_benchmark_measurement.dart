/// Counts actual timer intervals independently of the requested browser delay.
final class ActionDelayMeasurement {
  int actionCount = 0;
  Duration actualDelay = Duration.zero;
  void record(Duration elapsed) {
    actionCount++;
    actualDelay += elapsed;
  }

  Duration overhead(Duration measuredTotal) {
    if (measuredTotal < actualDelay) {
      throw StateError('Action time exceeds measured operation');
    }
    return measuredTotal - actualDelay;
  }
}
