/// @docImport 'memoizer.dart';
library;

import 'dart:async';
import 'dart:collection';

/// An owner-scoped, capacity-bounded LRU cache with monotonic TTL expiration
/// and in-flight asynchronous deduplication.
///
/// TTL countdowns begin when a computation completes and measure elapsed
/// monotonic time. Invalidating, evicting, or disposing an entry never cancels
/// caller-owned work; existing callers still receive its result, which cannot
/// overwrite a replacement entry. Keys must retain stable equality and hash
/// codes.
///
/// ### Ownership and lifecycle
///
/// The creator owns this cache and calls [dispose] on teardown to release
/// retained entries. Calling [dispose] more than once is safe and has no
/// effect.
///
/// ```dart
/// final cache = MemoizationCache<String, String>(maxEntries: 64);
/// final name = await cache.run(
///   'user:42',
///   () async => 'Ada',
///   ttl: const Duration(minutes: 5),
/// );
/// cache.dispose();
/// ```
///
/// See also:
///
/// * [Memoizer], which provides global static tag-based memoization.
final class MemoizationCache<K, V> {
  /// Creates a cache bounded by [maxEntries], including pending entries.
  ///
  /// [maxEntries] defaults to `256` and must be positive. An optional
  /// monotonic [clock] supports deterministic testing; the default clock is an
  /// instance-owned stopwatch.
  MemoizationCache({this.maxEntries = 256, Duration Function()? clock})
    : _customClock = clock {
    if (maxEntries < 1) throw ArgumentError.value(maxEntries, 'maxEntries');
  }

  /// Maximum retained entries, including pending computations.
  ///
  /// Defaults to `256`.
  final int maxEntries;
  final Duration Function()? _customClock;
  Stopwatch? _defaultWatch;
  var _entries = HashMap<K, _CacheNode<K, V>>();
  _CacheNode<K, V>? _head; // Least recently used.
  _CacheNode<K, V>? _tail; // Most recently used.
  int _ttlCount = 0;
  bool _disposed = false;
  int? _nextExpiryMicros;
  int _mutationVersion = 0;
  int _clearEpoch = 0;

  @pragma('vm:prefer-inline')
  int _nowMicros() {
    final custom = _customClock;
    if (custom != null) return custom().inMicroseconds;
    final watch = _defaultWatch ??= (Stopwatch()..start());
    return watch.elapsedMicroseconds;
  }

  /// Whether this owner has been disposed.
  bool get isDisposed => _disposed;

  /// Retained, non-expired entries.
  ///
  /// Reading this property prunes expired values.
  int get count {
    removeExpired();
    return _entries.length;
  }

  /// Snapshot of retained keys in least-to-most-recently-used order.
  List<K> get keys {
    removeExpired();
    if (_entries.isEmpty) return const [];
    final result = <K>[];
    for (var node = _head; node != null; node = node.next) {
      result.add(node.key);
    }
    return List<K>.unmodifiable(result);
  }

  void _appendNode(_CacheNode<K, V> node) {
    final tail = _tail;
    node
      ..prev = tail
      ..next = null
      .._listEpoch = _clearEpoch
      .._insertedVersion = _mutationVersion;
    if (tail == null) {
      _head = node;
    } else {
      tail.next = node;
    }
    _tail = node;
    if (node.expiresAtMicros != null) {
      _ttlCount++;
      _recordExpiry(node.expiresAtMicros);
    }
  }

  void _unlinkNode(_CacheNode<K, V> node) {
    if (node._listEpoch != _clearEpoch) return;
    final prev = node.prev;
    final next = node.next;
    if (prev == null) {
      _head = next;
    } else {
      prev.next = next;
    }
    if (next == null) {
      _tail = prev;
    } else {
      next.prev = prev;
    }
    node
      ..prev = null
      ..next = null
      .._listEpoch = -1;
    if (node.expiresAtMicros != null) {
      _ttlCount--;
      if (_ttlCount <= 0) {
        _ttlCount = 0;
        _nextExpiryMicros = null;
      }
    }
  }

  @pragma('vm:prefer-inline')
  void _moveToTail(_CacheNode<K, V> node) {
    if (identical(node, _tail)) return;
    final prev = node.prev;
    final next = node.next;
    if (prev == null) {
      _head = next;
    } else {
      prev.next = next;
    }
    if (next != null) {
      next.prev = prev;
    }
    final tail = _tail!..next = node;
    node
      ..prev = tail
      ..next = null;
    _tail = node;
  }

  @pragma('vm:prefer-inline')
  void _resetEmpty() {
    _entries = HashMap<K, _CacheNode<K, V>>();
    _head = null;
    _tail = null;
    _ttlCount = 0;
    _nextExpiryMicros = null;
  }

  @pragma('vm:prefer-inline')
  void _setNodeExpiry(_CacheNode<K, V> node, int? expiry) {
    final hadExpiry = node.expiresAtMicros != null;
    node.expiresAtMicros = expiry;
    if (node._listEpoch != _clearEpoch) return;
    if (expiry != null) {
      if (!hadExpiry) _ttlCount++;
      _recordExpiry(expiry);
    } else if (hadExpiry) {
      _ttlCount--;
      if (_ttlCount <= 0) {
        _ttlCount = 0;
        _nextExpiryMicros = null;
      }
    }
  }

  @pragma('vm:prefer-inline')
  bool _isNodeLinked(_CacheNode<K, V> node) =>
      node._listEpoch == _clearEpoch &&
      (node.prev != null || node.next != null || identical(_head, node));

  @pragma('vm:prefer-inline')
  void _insertNode(K key, _CacheNode<K, V> node) {
    _entries[key] = node;
    _appendNode(node);
    _mutationVersion++;
  }

  void _removeNode(_CacheNode<K, V> node) {
    if (!_isNodeLinked(node)) return;
    _unlinkNode(node);
    _entries.remove(node.key);
    _mutationVersion++;
  }

  void _removeKey(K key) {
    final node = _entries.remove(key);
    if (node != null) {
      _unlinkNode(node);
      _mutationVersion++;
    }
  }

  /// Runs or joins a computation and caches its value.
  ///
  /// A hit, including a pending hit, refreshes LRU order. A forced refresh
  /// replaces ownership without canceling the previous caller's future; if the
  /// refresh fails and [cacheErrors] is `false`, a prior non-expired completed
  /// value is restored unless another call replaced or cleared the key.
  /// Computation must not await its own pending cache entry.
  /// Errors are retried by default; [cacheErrors] retains the failed future
  /// with the same TTL. A failing TTL clock evicts the entry and fails a
  /// successful computation's returned future; an existing computation error
  /// remains the returned failure. Entries without TTL do not read the clock.
  /// Throws [ArgumentError] if [ttl] is negative.
  Future<V> run(
    K key,
    FutureOr<V> Function() computation, {
    Duration? ttl,
    bool forceRefresh = false,
    bool cacheErrors = false,
  }) {
    _checkOpen();
    if (ttl != null && ttl < Duration.zero) {
      throw ArgumentError.value(ttl, 'ttl', 'Must not be negative.');
    }
    final existing = _lookup(key, touch: true);
    _checkOpen();
    if (!forceRefresh && existing != null) return existing.future;

    final _CacheNode<K, V> node;
    _CacheNode<K, V>? previousValueNode;
    if (existing != null) {
      if (forceRefresh &&
          existing.hasValue &&
          !existing.isPending &&
          !existing.hasError) {
        previousValueNode = existing;
      }
      _removeNode(existing);
      node = _CacheNode<K, V>(key);
      _insertNode(key, node);
    } else if (_entries.length >= maxEntries) {
      if (_nextExpiryMicros != null) {
        final verBeforePrune = _mutationVersion;
        removeExpired();
        _checkOpen();
        if (_mutationVersion != verBeforePrune) {
          final afterPrune = _lookup(key, touch: true);
          _checkOpen();
          if (afterPrune != null) {
            if (!forceRefresh) return afterPrune.future;
            if (afterPrune.hasValue &&
                !afterPrune.isPending &&
                !afterPrune.hasError) {
              previousValueNode = afterPrune;
            }
            _removeNode(afterPrune);
          }
        }
      }
      if (_entries.length >= maxEntries) {
        final oldest = _head;
        if (oldest != null && !oldest.isPending && oldest.completer == null) {
          // Recycle completed LRU node in-place: zero allocation on steady-
          // state eviction.
          _unlinkNode(oldest);
          _entries.remove(oldest.key);
          oldest
            ..key = key
            ..value = null
            ..hasValue = false
            ..hasError = false
            ..isPending = true
            ..expiresAtMicros = null
            .._future = null;
          _insertNode(key, oldest);
          node = oldest;
        } else {
          if (oldest != null) _removeNode(oldest);
          node = _CacheNode<K, V>(key);
          _insertNode(key, node);
        }
      } else {
        node = _CacheNode<K, V>(key);
        _insertNode(key, node);
      }
    } else {
      node = _CacheNode<K, V>(key);
      _insertNode(key, node);
    }

    final versionBeforeCompute = _mutationVersion;
    final FutureOr<V> result;
    try {
      result = computation();
    } on Object catch (error, stack) {
      _finalizeError(node, ttl, cacheErrors, previous: previousValueNode);
      if (node.completer case final completer?) {
        completer.completeError(error, stack);
        return completer.future;
      }
      return node._future = Future<V>.error(error, stack);
    }

    if (result is Future<V>) {
      final completer = node.completer ??= Completer<V>();
      node._future ??= completer.future;
      try {
        unawaited(
          result.then<void>(
            (value) {
              try {
                if (_isNodeLinked(node)) {
                  if (ttl == Duration.zero) {
                    // Zero TTL expires immediately on completion; validate any
                    // injected clock without retaining a dead entry.
                    _nowMicros();
                    _removeNode(node);
                  } else {
                    final expiry = ttl == null
                        ? null
                        : _computeExpiryMicros(_nowMicros(), ttl);
                    if (_isNodeLinked(node)) {
                      node
                        ..value = value
                        ..hasValue = true
                        ..isPending = false;
                      _setNodeExpiry(node, expiry);
                    }
                  }
                }
                completer.complete(value);
              } on Object catch (error, stack) {
                _removeNode(node);
                completer.completeError(error, stack);
              }
            },
            onError: (Object error, StackTrace stack) {
              _finalizeError(
                node,
                ttl,
                cacheErrors,
                previous: previousValueNode,
              );
              completer.completeError(error, stack);
            },
          ),
        );
      } on Object catch (error, stack) {
        _removeNode(node);
        completer.completeError(error, stack);
      }
      return completer.future;
    }

    // Synchronous value fast path: avoids Completer, Future.sync, and .then.
    try {
      final stillOwned =
          _mutationVersion == versionBeforeCompute || _isNodeLinked(node);
      if (stillOwned) {
        if (ttl == Duration.zero) {
          _nowMicros();
          _removeNode(node);
        } else if (ttl == null) {
          node
            ..value = result
            ..hasValue = true
            ..isPending = false
            ..expiresAtMicros = null;
        } else {
          final expiry = _computeExpiryMicros(_nowMicros(), ttl);
          if (_mutationVersion == versionBeforeCompute || _isNodeLinked(node)) {
            node
              ..value = result
              ..hasValue = true
              ..isPending = false;
            _setNodeExpiry(node, expiry);
          }
        }
      }
      if (node.completer case final completer?) {
        completer.complete(result);
        return completer.future;
      }
      return node._future = Future<V>.value(result);
    } on Object catch (error, stack) {
      _removeNode(node);
      if (node.completer case final completer?) {
        completer.completeError(error, stack);
        return completer.future;
      }
      return node._future = Future<V>.error(error, stack);
    }
  }

  void _finalizeError(
    _CacheNode<K, V> node,
    Duration? ttl,
    bool cacheErrors, {
    _CacheNode<K, V>? previous,
  }) {
    if (!_isNodeLinked(node)) return;
    if (!cacheErrors) {
      _removeNode(node);
      if (previous != null && !_disposed && !_entries.containsKey(node.key)) {
        final expiry = previous.expiresAtMicros;
        if (expiry != null) {
          try {
            final now = _nowMicros();
            if (_disposed || _entries.containsKey(node.key) || now >= expiry) {
              return;
            }
          } on Object {
            return;
          }
        }
        if (_entries.length < maxEntries) {
          _insertNode(node.key, previous);
        }
      }
      return;
    }
    try {
      if (ttl == Duration.zero) {
        _nowMicros();
        _removeNode(node);
      } else {
        final expiry = ttl == null
            ? null
            : _computeExpiryMicros(_nowMicros(), ttl);
        if (_isNodeLinked(node)) {
          node
            ..hasError = true
            ..isPending = false;
          _setNodeExpiry(node, expiry);
        }
      }
    } on Object {
      _removeNode(node);
    }
  }

  @pragma('vm:prefer-inline')
  void _checkOpen() {
    if (_disposed) throw StateError('MemoizationCache is disposed.');
  }

  static int? _computeExpiryMicros(int now, Duration ttl) {
    final ttlMicros = ttl.inMicroseconds;
    final sum = now + ttlMicros;
    if (sum < now || sum - ttlMicros != now) return null;
    return sum;
  }

  _CacheNode<K, V>? _lookup(K key, {required bool touch}) {
    final node = _entries[key];
    if (node == null) return null;
    final expiry = node.expiresAtMicros;
    if (expiry != null) {
      final verBeforeClock = _mutationVersion;
      final insertedVer = node._insertedVersion;
      final now = _nowMicros();
      if (_disposed) return null;
      if (_mutationVersion != verBeforeClock) {
        if (!_isNodeLinked(node) || node._insertedVersion != insertedVer) {
          final replacement = _entries[key];
          if (replacement == null) return null;
          final repExpiry = replacement.expiresAtMicros;
          if (repExpiry != null && now >= repExpiry) {
            _removeNode(replacement);
            return null;
          }
          if (touch) _moveToTail(replacement);
          return replacement;
        }
      }
      if (now >= expiry) {
        _removeNode(node);
        return null;
      }
    }
    if (touch) _moveToTail(node);
    return node;
  }

  /// Reads a completed value for [key], returning `null` for missing, pending,
  /// or expired entries.
  ///
  /// Promotes a cache hit to most-recently-used. Calling [hasValue]
  /// distinguishes a cached `null` from a cache miss.
  V? getValue(K key) => _lookup(key, touch: true)?.value;

  /// Returns whether a completed value (including `null`) is cached for [key]
  /// without mutating LRU eviction order.
  bool hasValue(K key) => _lookup(key, touch: false)?.hasValue ?? false;

  /// Returns whether a failed computation is cached for [key] via
  /// `cacheErrors: true`.
  bool hasError(K key) => _lookup(key, touch: false)?.hasError ?? false;

  /// Returns whether an owned computation for [key] has not yet completed
  /// without mutating LRU eviction order.
  bool isPending(K key) => _lookup(key, touch: false)?.isPending ?? false;

  /// Invalidates the entry for [key] without canceling its caller-owned work.
  void clear(K key) => _removeKey(key);

  /// Invalidates every entry whose key satisfies [test] without canceling
  /// caller-owned work.
  void clearWhere(bool Function(K key) test) {
    if (_head == null) return;
    final snapshot = <(_CacheNode<K, V>, K, int)>[
      for (var node = _head; node != null; node = node.next)
        (node, node.key, node._insertedVersion),
    ];
    for (var i = 0; i < snapshot.length; i++) {
      final (node, key, version) = snapshot[i];
      if (_disposed ||
          !_isNodeLinked(node) ||
          node._insertedVersion != version) {
        continue;
      }
      if (test(key) &&
          !_disposed &&
          _isNodeLinked(node) &&
          node._insertedVersion == version) {
        _removeNode(node);
      }
    }
  }

  /// Invalidates all entries without canceling caller-owned work.
  void clearAll() {
    _resetEmpty();
    _clearEpoch++;
    _mutationVersion++;
  }

  /// Removes expired completed entries.
  ///
  /// Pending computations do not expire.
  void removeExpired() {
    if (_disposed || _head == null || _ttlCount == 0) {
      _nextExpiryMicros = null;
      return;
    }
    final next = _nextExpiryMicros;
    if (next == null) return;
    final now = _nowMicros();
    if (_disposed || _head == null || _ttlCount == 0) {
      _nextExpiryMicros = null;
      return;
    }
    final currentNext = _nextExpiryMicros;
    if (currentNext == null || now < currentNext) return;
    _nextExpiryMicros = null;
    var node = _head;
    while (node != null) {
      final after = node.next;
      final expiry = node.expiresAtMicros;
      if (expiry != null) {
        if (now >= expiry) {
          _removeNode(node);
        } else {
          _recordExpiry(expiry);
        }
      }
      node = after;
    }
  }

  @pragma('vm:prefer-inline')
  void _recordExpiry(int? expiry) {
    if (expiry != null &&
        (_nextExpiryMicros == null || expiry < _nextExpiryMicros!)) {
      _nextExpiryMicros = expiry;
    }
  }

  /// Releases all ownership and rejects new computations.
  ///
  /// Safe to call repeatedly.
  void dispose() {
    _disposed = true;
    clearAll();
  }
}

final class _CacheNode<K, V> {
  _CacheNode(this.key);

  K key;
  _CacheNode<K, V>? prev;
  _CacheNode<K, V>? next;
  Completer<V>? completer;
  Future<V>? _future;
  Future<V> get future => _future ??= (completer ??= Completer<V>()).future;
  V? value;
  bool hasValue = false;
  bool hasError = false;
  bool isPending = true;
  int? expiresAtMicros;
  int _listEpoch = -1;
  int _insertedVersion = -1;
}
