/// @docImport '../scheduling/debouncer.dart';
/// @docImport '../scheduling/throttler.dart';
/// @docImport 'memoization_cache.dart';
library;

import 'dart:async';

import 'package:meta/meta.dart';
import 'package:mz_core/src/memoization/refreshable_entry.dart';

// Monotonic elapsed time shared by every Memoizer entry.
final Stopwatch _elapsed = Stopwatch()..start();

// The TTL clock: Memoizer.debugElapsedTime in debug builds, else real.
Duration _now() {
  Duration Function()? clock;
  assert(() {
    clock = Memoizer.debugElapsedTime;
    return true;
  }(), '');
  return clock?.call() ?? _elapsed.elapsed;
}

// A cached entry with completer and optional expiration.
//
// The TTL starts when the computation completes; pending entries never expire.
final class _MemoizerEntry<T>
    extends RefreshableEntry<_MemoizerEntry<dynamic>> {
  _MemoizerEntry(this.completer);

  final Completer<T> completer;
  Duration? _expiresAt;
  T? _cachedValue;
  bool _hasValue = false;

  bool get isExpired => switch (_expiresAt) {
    final expiry? => _now() >= expiry,
    null => false,
  };

  bool get hasError => completer.isCompleted && !_hasValue;

  // Records the value and TTL on completion.
  void recordValue(T value, Duration? expiry) {
    dropReplaced();
    _cachedValue = value;
    _hasValue = true;
    _expiresAt = expiry;
  }

  // Returns the cached value (only valid after recordValue is called).
  T? get value => _hasValue ? _cachedValue : null;

  // Whether this entry holds a cached value.
  bool get hasValue => _hasValue;
}

/// Static tag-based utility class for memoizing asynchronous operations
/// globally.
///
/// Consider [MemoizationCache] for owner-scoped, capacity-bounded LRU caching.
/// [Memoizer] holds entries in an unbounded global map until explicitly cleared
/// with [clear] or [clearAll], or evicted via [removeExpired].
///
/// ```dart
/// final profile = await Memoizer.run(
///   'profile:42',
///   () => fetchProfile('42'),
///   ttl: const Duration(minutes: 5),
/// );
/// Memoizer.clear('profile:42');
/// ```
///
/// See also:
///
/// * [MemoizationCache], which provides owner-scoped bounded LRU caching.
/// * [Debouncer], which delays execution until calls stop.
/// * [Throttler], which limits execution frequency.
abstract final class Memoizer {
  static final Map<String, _MemoizerEntry<dynamic>> _entries = {};

  /// An optional override for the monotonic TTL clock in debug builds,
  /// intended for fake-time tests.
  ///
  /// Must be non-decreasing. Ignored when assertions are disabled so release
  /// builds always use the real clock. Resetting this field to `null` after a
  /// test restores the default clock.
  @visibleForTesting
  static Duration Function()? debugElapsedTime;

  /// Runs [computation] and caches the result under [tag].
  ///
  /// If a valid, non-expired cached entry of type [T] exists for [tag] and
  /// [forceRefresh] is `false`, returns its shared [Future] without running
  /// [computation].
  ///
  /// If [ttl] is provided, the cached entry expires that long after the
  /// computation completes on a monotonic clock. Pending computations never
  /// expire. Throws [ArgumentError] if [ttl] is negative.
  ///
  /// If [cacheErrors] is `false` (default), failed computations are evicted
  /// and retried on the next call. After a failed refresh what it replaced
  /// counts again, unless that has expired or [tag] was cleared: the last
  /// value, or an earlier refresh that is still under way.
  static Future<T> run<T>(
    String tag,
    Future<T> Function() computation, {
    bool forceRefresh = false,
    Duration? ttl,
    bool cacheErrors = false,
  }) {
    if (ttl != null && ttl < Duration.zero) {
      throw ArgumentError.value(ttl, 'ttl', 'Must not be negative.');
    }
    if (!forceRefresh) {
      final existing = _entries[tag];
      if (existing != null) {
        if (existing.isExpired) {
          if (identical(_entries[tag], existing)) _entries.remove(tag);
        } else {
          final future = existing.completer.future;
          if (future is Future<T>) return future;
        }
      }
    }

    final completer = Completer<T>();
    final entry = _MemoizerEntry<T>(completer);
    if (_entries[tag] case final replaced? when !replaced.hasError) {
      entry.replace(replaced);
    }
    _entries[tag] = entry;
    bool counts() => identical(_entries[tag], entry) || entry.isReplaced;

    try {
      unawaited(
        Future<T>.sync(computation).then<void>(
          (value) {
            try {
              if (counts()) {
                final expiry = ttl == null ? null : _computeExpiry(_now(), ttl);
                if (counts()) entry.recordValue(value, expiry);
                if (ttl == Duration.zero && identical(_entries[tag], entry)) {
                  _entries.remove(tag);
                }
              }
              completer.complete(value);
            } on Object catch (error, stackTrace) {
              entry.leave();
              if (identical(_entries[tag], entry)) _entries.remove(tag);
              completer.completeError(error, stackTrace);
            }
          },
          onError: (Object error, StackTrace stackTrace) {
            final previous = entry.leave();
            if (identical(_entries[tag], entry)) {
              if (cacheErrors) {
                try {
                  if (ttl == Duration.zero) {
                    _now();
                    if (identical(_entries[tag], entry)) _entries.remove(tag);
                  } else {
                    final expiry = ttl == null
                        ? null
                        : _computeExpiry(_now(), ttl);
                    if (identical(_entries[tag], entry)) {
                      entry._expiresAt = expiry;
                    }
                  }
                } on Object {
                  if (identical(_entries[tag], entry)) _entries.remove(tag);
                }
              } else {
                _entries.remove(tag);
                _restore(tag, previous);
              }
            }
            completer.completeError(error, stackTrace);
          },
        ),
      );
    } on Object catch (error, stackTrace) {
      entry.leave();
      if (identical(_entries[tag], entry)) _entries.remove(tag);
      completer.completeError(error, stackTrace);
    }

    return completer.future;
  }

  static void _restore(String tag, _MemoizerEntry<dynamic>? previous) {
    try {
      if (previous != null && !previous.isExpired) {
        _entries.putIfAbsent(tag, () => previous);
      }
    } on Object {
      // Without a clock nothing says that the value is still good.
    }
  }

  /// Returns the cached value for [tag], or `null` if missing, pending,
  /// expired, or stored under an incompatible type.
  static T? getValue<T>(String tag) {
    final entry = _entries[tag];
    if (entry == null) return null;
    if (entry.isExpired) {
      if (identical(_entries[tag], entry)) _entries.remove(tag);
      return null;
    }
    if (!entry.hasValue) return null;
    final Object? value = entry.value;
    return value is T ? value : null;
  }

  /// Returns whether there is a valid (non-expired) cached value for [tag].
  static bool hasValue(String tag) {
    final entry = _entries[tag];
    if (entry == null) return false;
    if (entry.isExpired) {
      if (identical(_entries[tag], entry)) _entries.remove(tag);
      return false;
    }
    return entry.hasValue;
  }

  /// Returns whether there is an in-flight computation for [tag].
  static bool isPending(String tag) {
    final entry = _entries[tag];
    return entry != null && !entry.completer.isCompleted;
  }

  /// Clears the cached value for [tag].
  static void clear(String tag) {
    _entries.remove(tag);
  }

  /// Clears all cached values.
  static void clearAll() {
    _entries.clear();
  }

  /// Returns the number of retained entries (including pending).
  static int count() => _entries.length;

  /// An unmodifiable snapshot of all retained tags.
  ///
  /// Safe to iterate while calling [clear] on matching tags.
  static List<String> get tags => List<String>.unmodifiable(_entries.keys);

  /// Removes all expired entries from the cache.
  static void removeExpired() {
    if (_entries.isEmpty) return;
    final snapshot = _entries.entries.toList(growable: false);
    for (final MapEntry(:key, :value) in snapshot) {
      if (value.isExpired && identical(_entries[key], value)) {
        _entries.remove(key);
      }
    }
  }

  static Duration? _computeExpiry(Duration now, Duration ttl) {
    final nowMicros = now.inMicroseconds;
    final ttlMicros = ttl.inMicroseconds;
    final sum = nowMicros + ttlMicros;
    if (sum < nowMicros || sum - ttlMicros != nowMicros) return null;
    return Duration(microseconds: sum);
  }
}
