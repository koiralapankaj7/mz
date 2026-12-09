/// @docImport 'package:mz_core/src/controllers/controllers.dart';
library;

/// A standalone value container that tracks a caller value and its previous
/// value without notification dependencies.
///
/// Equality checks run caller code. Nested successful updates or explicit
/// [invalidatePendingUpdates] calls during an equality check prevent an older
/// outer update from overwriting newer state. Values are retained directly
/// without wrapping them in envelope objects.
///
/// See also:
///
/// * [ValueController], which wraps [ValueState] with keyed notifications.
final class ValueState<T> {
  /// Creates a [ValueState] initialized with [value] and no previous value.
  ValueState(T value) : _value = value;

  T _value;
  T? _previousValue;
  bool _hasPreviousValue = false;
  int _revision = 0;

  /// The current stored value.
  T get value => _value;

  /// The value preceding the most recent successful update, or `null` if no
  /// update has occurred or the previous value was `null`.
  ///
  /// The [hasPreviousValue] property distinguishes an unset history from a
  /// previous `null` value.
  T? get previousValue => _previousValue;

  /// Whether a successful update has captured a previous value.
  bool get hasPreviousValue => _hasPreviousValue;

  /// Applies [next] when it differs from [value] and remains current after
  /// equality evaluation returns.
  ///
  /// Returns `false` when [next] equals [value] or when an outer update was
  /// invalidated by a nested write or [invalidatePendingUpdates]. Errors thrown
  /// by `==` propagate without applying the outer write; already committed
  /// nested updates are not rolled back.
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

  /// Drops any retained [previousValue] reference so it can be garbage
  /// collected and resets [hasPreviousValue] to `false`.
  void clearPreviousValue() {
    _previousValue = null;
    _hasPreviousValue = false;
  }

  /// Invalidates any in-progress [update] calls currently evaluating equality
  /// without changing [value] or [previousValue].
  ///
  /// Called by owners such as [ValueController] on lifecycle transitions like
  /// disposal. Does not prevent future updates on its own.
  void invalidatePendingUpdates() => _revision++;
}
