import 'package:meta/meta.dart';

/// A sum of numbers that come and go.
///
/// It carries the rounding error of every addition (Neumaier), so that a large
/// number that comes and goes leaves the small ones as they were.
@internal
final class RunningSum {
  double _sum = 0;
  double _error = 0;

  /// The sum of the numbers that were added and not removed.
  // An infinite or NaN sum has no rounding error to correct.
  double get value => _sum.isFinite ? _sum + _error : _sum;

  /// Adds [delta].
  void add(double delta) {
    final next = _sum + delta;
    if (_sum.abs() >= delta.abs()) {
      _error += (_sum - next) + delta;
    } else {
      _error += (delta - next) + _sum;
    }
    _sum = next;
  }

  /// Takes [delta] out again; false when only a fresh sum is exact.
  bool remove(double delta) {
    if (!delta.isFinite || !_sum.isFinite) return false;
    add(-delta);
    final current = value;
    return current.isFinite && delta.abs() <= 1e8 * (current.abs() + 1.0);
  }
}
