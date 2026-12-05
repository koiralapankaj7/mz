/// Owns caller value/history state without notification dependencies.
///
/// Equality is caller code. Nested successful updates or explicit invalidation
/// during equality prevent an older update from overwriting newer state. Values
/// are retained directly; operations never substitute entity wrappers.
final class ValueState<T> {
  /// Creates state with no previous value.
  ValueState(T value) : _value = value;

  T _value;
  T? _previousValue;
  bool _hasPreviousValue = false;
  int _revision = 0;

  /// Current caller value.
  T get value => _value;

  /// Value preceding the most recent successful update, possibly null.
  T? get previousValue => _previousValue;

  /// Whether a successful update has captured a previous value.
  bool get hasPreviousValue => _hasPreviousValue;

  /// Applies [next] when unequal and still owned after equality returns.
  ///
  /// Returns false for equal values or invalidated outer updates. Equality
  /// errors propagate without applying the outer write. Already committed
  /// nested updates are not rolled back, including update-and-restore
  /// sequences.
  bool update(T next) {
    final revision = _revision;
    final equal = _value == next;
    if (_revision != revision || equal) return false;
    _revision++;
    _previousValue = _value;
    _hasPreviousValue = true;
    _value = next;
    return true;
  }

  /// Drops any retained [previousValue] reference so it can be collected.
  void clearPreviousValue() {
    _previousValue = null;
    _hasPreviousValue = false;
  }

  /// Invalidates updates currently evaluating equality without changing values.
  ///
  /// Owners call this when their lifecycle changes. It does not dispose this
  /// state or prevent later updates; each facade enforces its admission policy.
  void invalidatePendingUpdates() => _revision++;
}
