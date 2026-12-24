// RetryBackoff is a nominal strategy class.
// ignore_for_file: one_member_abstracts

/// @docImport 'dart:async';
/// @docImport 'package:mz_core/src/events/event_engine.dart';
/// @docImport 'package:mz_core/src/events/event_state.dart';
library;

import 'dart:math' as math;

/// {@template mz_core.RetryBackoff}
/// Strategy for calculating delay between retry attempts.
///
/// ## Backoff Strategies
///
/// Three backoff strategies are available:
///
/// ```dart
/// // Constant - same delay every time
/// final constant = RetryBackoff.constant(Duration(seconds: 1));
///
/// // Exponential - delays double: 1s, 2s, 4s, 8s...
/// final exponential = RetryBackoff.exponential(
///   initial: Duration(seconds: 1),
///   maxDelay: Duration(seconds: 30),
/// );
///
/// // Linear - delays increase by fixed amount: 1s, 2s, 3s, 4s...
/// final linear = RetryBackoff.linear(
///   initial: Duration(seconds: 1),
///   increment: Duration(seconds: 1),
/// );
/// ```
///
/// See also:
///
/// * [RetryPolicy], which combines backoff with retry attempt limits.
/// * [BaseEvent.retryPolicy], which attaches a retry policy to an event.
/// {@endtemplate}
abstract class RetryBackoff {
  /// Creates a constant backoff with fixed delay between retries.
  const factory RetryBackoff.constant(Duration delay) = _ConstantBackoff;

  /// Creates an exponential backoff with increasing delays.
  ///
  /// Delay doubles after each attempt: initial, 2x, 4x, 8x...
  /// Capped at [maxDelay] if provided.
  const factory RetryBackoff.exponential({
    required Duration initial,
    Duration? maxDelay,
    double multiplier,
  }) = _ExponentialBackoff;

  /// Creates a linear backoff with linearly increasing delays.
  ///
  /// Delay increases by [increment] after each attempt.
  const factory RetryBackoff.linear({
    required Duration initial,
    required Duration increment,
    Duration? maxDelay,
  }) = _LinearBackoff;

  /// Calculates the delay before the given retry attempt.
  ///
  /// [attempt] is 0-based (0 = first retry, 1 = second retry, etc.)
  Duration delay(int attempt);
}

// Maximum safe integer shared across Dart VM (64-bit) and JS/Web (53-bit).
const double _maxSafeDelayMicros = 9007199254740991;
const Duration _maxSafeDelay = Duration(microseconds: 9007199254740991);

class _ConstantBackoff implements RetryBackoff {
  const _ConstantBackoff(this._delay);
  final Duration _delay;

  @override
  Duration delay(int attempt) {
    if (attempt < 0) {
      throw ArgumentError.value(attempt, 'attempt', 'Must be non-negative');
    }
    return _delay.isNegative ? Duration.zero : _delay;
  }
}

class _ExponentialBackoff implements RetryBackoff {
  const _ExponentialBackoff({
    required this.initial,
    this.maxDelay,
    this.multiplier = 2.0,
  });

  final Duration initial;
  final Duration? maxDelay;
  final double multiplier;

  @override
  Duration delay(int attempt) {
    if (attempt < 0) {
      throw ArgumentError.value(attempt, 'attempt', 'Must be non-negative');
    }
    final cap = maxDelay;
    if (initial <= Duration.zero) return Duration.zero;
    final raw = initial.inMicroseconds * math.pow(multiplier, attempt);
    if (raw.isNaN || raw <= 0) return Duration.zero;
    if (!raw.isFinite || raw >= _maxSafeDelayMicros) {
      return cap != null && !cap.isNegative ? cap : _maxSafeDelay;
    }
    final duration = Duration(microseconds: raw.toInt());
    if (cap != null && duration > cap) {
      return cap.isNegative ? Duration.zero : cap;
    }
    return duration;
  }
}

class _LinearBackoff implements RetryBackoff {
  const _LinearBackoff({
    required this.initial,
    required this.increment,
    this.maxDelay,
  });

  final Duration initial;
  final Duration increment;
  final Duration? maxDelay;

  @override
  Duration delay(int attempt) {
    if (attempt < 0) {
      throw ArgumentError.value(attempt, 'attempt', 'Must be non-negative');
    }
    final cap = maxDelay;
    final raw =
        initial.inMicroseconds.toDouble() +
        increment.inMicroseconds.toDouble() * attempt;
    if (raw.isNaN || raw <= 0) return Duration.zero;
    if (!raw.isFinite || raw >= _maxSafeDelayMicros) {
      return cap != null && !cap.isNegative ? cap : _maxSafeDelay;
    }
    final duration = Duration(microseconds: raw.toInt());
    if (cap != null && duration > cap) {
      return cap.isNegative ? Duration.zero : cap;
    }
    return duration;
  }
}

/// {@template mz_core.RetryPolicy}
/// Policy for automatic event retries on failure.
///
/// Controls how many times an event should be retried and the delay
/// between attempts.
///
/// ## Basic Usage
///
/// Configuring retry with exponential backoff:
///
/// ```dart
/// RetryPolicy(
///   maxAttempts: 3,
///   backoff: RetryBackoff.exponential(
///     initial: Duration(seconds: 1),
///     maxDelay: Duration(seconds: 30),
///   ),
/// )
/// ```
///
/// ## Conditional Retry
///
/// Retry only specific errors:
///
/// ```dart
/// RetryPolicy(
///   maxAttempts: 3,
///   backoff: RetryBackoff.constant(Duration(seconds: 1)),
///   retryIf: (error) {
///     // Only retry network errors thrown by the action itself
///     return error is SocketException || error is TimeoutException;
///   },
/// )
/// ```
///
/// The policy only sees errors thrown by the event's action. When the
/// event's own [BaseEvent.timeout] elapses, the attempt is canceled
/// (an [EventCancel] with reason `'Event timed out'`) and the policy is not
/// consulted; a [TimeoutException] in `retryIf` matches only timeouts the
/// action raises itself, such as an HTTP client timeout.
///
/// See also:
///
/// * [RetryBackoff], which calculates delays between retry attempts.
/// * [BaseEvent.retryPolicy], which configures automatic retries for events.
/// * [EventRetry], which represents a pending retry state.
/// {@endtemplate}
class RetryPolicy {
  /// Creates a retry policy.
  ///
  /// [maxAttempts] is the maximum number of retry attempts (not including
  /// the initial attempt). Must be >= 1.
  ///
  /// [backoff] determines the delay between attempts.
  ///
  /// [retryIf] is an optional predicate to determine if a specific error
  /// should be retried. Defaults to retrying all errors.
  const RetryPolicy({
    required this.maxAttempts,
    required this.backoff,
    this.retryIf,
  }) : assert(maxAttempts >= 1, 'maxAttempts must be >= 1');

  /// Maximum number of retry attempts.
  final int maxAttempts;

  /// Strategy for calculating delay between attempts.
  final RetryBackoff backoff;

  /// Optional predicate to determine if an error should be retried.
  ///
  /// If `null`, all errors are retried. If provided, only errors where
  /// this returns `true` trigger a retry.
  final bool Function(Object error)? retryIf;

  /// Returns whether [error] should be retried on the given [attempt].
  bool shouldRetry(int attempt, Object error) {
    if (maxAttempts < 1 || attempt < 0 || attempt >= maxAttempts) return false;
    if (retryIf != null && !retryIf!(error)) return false;
    return true;
  }

  /// Returns the delay before the given retry [attempt].
  Duration getDelay(int attempt) => backoff.delay(attempt);
}
