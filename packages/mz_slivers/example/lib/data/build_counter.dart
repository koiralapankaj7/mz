import 'dart:async';

import 'package:flutter/foundation.dart';

/// Counts builds per key so pages can show which rows actually rebuilt.
class BuildCounter extends ChangeNotifier {
  final Map<String, int> _counts = {};
  int _total = 0;
  bool _scheduled = false;

  /// Builds recorded for [key].
  int countOf(String key) => _counts[key] ?? 0;

  /// Builds recorded in total since the last [reset].
  int get total => _total;

  /// The most builds any single key recorded since the last [reset].
  int get maxPerKey =>
      _counts.values.fold(0, (max, count) => count > max ? count : max);

  /// Records one build of [key]; listeners hear about it after the frame.
  void record(String key) {
    _counts[key] = countOf(key) + 1;
    _total++;
    if (_scheduled) return;
    _scheduled = true;
    unawaited(
      Future<void>.microtask(() {
        _scheduled = false;
        if (hasListeners) notifyListeners();
      }),
    );
  }

  /// Clears every count.
  void reset() {
    _counts.clear();
    _total = 0;
    notifyListeners();
  }
}
