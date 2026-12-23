import 'dart:async';
import 'dart:collection';

import 'package:listen/listen.dart' show Listenable, ValueListenable;
import 'package:meta/meta.dart';
import 'package:mz_core/src/controllers/value_state.dart';
import 'package:mz_core/src/disposal_scope.dart';

/// Signature for notification callbacks that receive no payload.
typedef NotificationCallback = void Function();

/// Signature for payload-aware notification callbacks receiving `(key, value)`.
typedef KeyValueCallback = void Function(Object? key, Object? value);

/// Signature for predicates determining whether a registration accepts a
/// notification's `(key, value)` pair.
typedef NotificationPredicate = bool Function(Object? key, Object? value);

/// Signature for error handlers receiving exceptions thrown during listener
/// delivery or predicate evaluation.
typedef NotificationErrorHandler =
    void Function(Object error, StackTrace stack);

/// A constructible or mixin-based pure-Dart controller with keyed and
/// payload-aware notifications.
///
/// Plain global and keyed [NotificationCallback] registrations store a single
/// callback directly without list allocation and upgrade to a list at two or
/// more listeners, delivering with zero allocations on steady-state
/// [notifyListeners] calls. Payload ([addPayloadListener]) and
/// predicate-filtered listeners live in lazy side tables that stay `null`
/// unless used.
///
/// Plain callbacks (without a predicate) deduplicate per scope (global or a
/// specific key). Within a single [notifyListeners] call, a listener matching
/// multiple notified keys or both global and a key runs at most once.
///
/// Removals during active dispatch take effect immediately; additions apply to
/// subsequent notifications. Calling [dispose] immediately halts further
/// delivery and releases all retained callbacks. Listener and predicate errors
/// are isolated through [notificationErrorHandler] (defaulting to
/// [Zone.current]'s uncaught error handler).
///
/// ### Ownership and lifecycle
///
/// The creator owns this controller and is responsible for calling [dispose]
/// when it is no longer needed. Calling [dispose] more than once is safe and
/// has no effect.
///
/// ```dart
/// final controller = Controller();
/// final sub = controller.listenPayload(
///   (key, value) => print('$key -> $value'),
///   key: ['row:1', 'row:2'],
/// );
///
/// controller.notifyListeners(key: 'row:1', value: 'updated');
/// sub.dispose();
/// controller.dispose();
/// ```
///
/// See also:
///
/// * [ValueController], which manages a single reactive value with equality
///   checks and previous-value history.
/// * [ListenerSubscription], which provides the detachable handle returned by
///   [listen] and [listenPayload].
/// * [DisposalScope], which coordinates deterministic teardown of controllers
///   and subscriptions.
mixin class Controller implements Listenable {
  /// Creates a [Controller] whose uncaught notification errors are routed to
  /// [Zone.current].
  Controller();

  /// Creates a [Controller] with an explicit notification error boundary
  /// [onError].
  factory Controller.withErrorHandler(NotificationErrorHandler onError) =>
      Controller().._errorHandler = onError;

  NotificationErrorHandler? _errorHandler;

  // Plain slot: null | NotificationCallback | List<NotificationCallback?>.
  Object? _global;
  Map<Object, Object>? _keyed;
  List<_ComplexEntry>? _globalComplex;
  Map<Object, List<_ComplexEntry>>? _keyedComplex;

  int _notifyingDepth = 0;
  bool _hasTombstones = false;
  int _keyedMutationVersion = 0;
  int _nextToken = 0;
  int _changeVersion = 0;
  int _configuring = 0;
  bool _disposed = false;

  /// The optional error boundary receiving listener and predicate exceptions.
  ///
  /// When `null`, uncaught errors are reported to [Zone.current].
  @protected
  NotificationErrorHandler? get notificationErrorHandler => _errorHandler;

  @protected
  set notificationErrorHandler(NotificationErrorHandler? handler) =>
      _errorHandler = handler;

  /// Whether [dispose] has been called on this controller.
  bool get isDisposed => _disposed;

  /// Whether any global or keyed listeners are currently registered.
  bool get hasListeners {
    if (_disposed) return false;
    if (!_hasTombstones) {
      return _global != null ||
          _globalComplex != null ||
          _keyed != null ||
          _keyedComplex != null;
    }
    if (globalListenersCount > 0) return true;
    for (final v in _keyed?.values ?? const <Object>[]) {
      if (_plainCount(v) > 0) return true;
    }
    for (final list in _keyedComplex?.values ?? const <List<_ComplexEntry>>[]) {
      if (_complexCount(list) > 0) return true;
    }
    return false;
  }

  /// The number of currently registered global listeners.
  int get globalListenersCount =>
      _disposed ? 0 : _plainCount(_global) + _complexCount(_globalComplex);

  /// Returns the number of listeners currently registered for [key].
  int keyedListenersCount(Object key) => _disposed
      ? 0
      : _plainCount(_keyed?[key]) + _complexCount(_keyedComplex?[key]);

  /// The monotonic version counter incremented by `1` on every
  /// [notifyListeners] call while not disposed, including calls made inside
  /// [applyConfigured].
  int get changeVersion => _changeVersion;

  /// Whether an [applyConfigured] block is currently executing.
  bool get isConfiguring => _configuring > 0;

  /// Runs [changes] as configured state: [changeVersion] advances for each
  /// [notifyListeners] call inside [changes], but no listener is notified.
  R applyConfigured<R>(R Function() changes) {
    _configuring++;
    try {
      return changes();
    } finally {
      _configuring--;
    }
  }

  /// Registers [listener] for global notifications (`key == null`), a single
  /// [key], or each non-null element of a flat [Iterable] of keys.
  ///
  /// Plain registrations (without [predicate]) deduplicate per scope.
  /// No-op when [isDisposed].
  @override
  void addListener(
    NotificationCallback listener, {
    Object? key,
    NotificationPredicate? predicate,
  }) {
    if (_disposed) return;
    if (predicate != null) {
      _addComplex(listener, key, predicate, voidCallback: listener);
      return;
    }
    if (key == null) {
      _global = _addToPlainSlot(_global, listener);
    } else if (key is Iterable<Object?>) {
      final keys = _uniqueKeys(key);
      if (_disposed) return;
      for (final k in keys) {
        _addKeyedVoid(k, listener);
      }
    } else {
      _addKeyedVoid(key, listener);
    }
  }

  /// Removes [listener] from global notifications (`key == null`), a single
  /// [key], or each non-null element of a flat [Iterable] of keys.
  @override
  void removeListener(NotificationCallback listener, {Object? key}) {
    if (_disposed) return;
    if (key == null) {
      final (removed, next) = _removeFromPlainSlot(
        _global,
        listener,
        tombstoneSingle: false,
      );
      _global = next;
      if (!removed) _removeComplexGlobal(listener, isPayload: false);
      return;
    }
    if (key is Iterable<Object?>) {
      final keys = _uniqueKeys(key);
      if (_disposed) return;
      for (final k in keys) {
        _removeKeyedVoid(k, listener);
      }
      return;
    }
    _removeKeyedVoid(key, listener);
  }

  /// Registers a payload-aware [listener] receiving `(key, value)` pairs.
  ///
  /// Supports global (`key == null`), single [key], or a flat [Iterable] of
  /// keys, with an optional [predicate]. No-op when [isDisposed].
  void addPayloadListener(
    KeyValueCallback listener, {
    Object? key,
    NotificationPredicate? predicate,
  }) {
    if (_disposed) return;
    _addComplex(listener, key, predicate, payloadCallback: listener);
  }

  /// Removes a payload-aware [listener] registered via [addPayloadListener].
  void removePayloadListener(KeyValueCallback listener, {Object? key}) {
    if (_disposed) return;
    if (key == null) {
      _removeComplexGlobal(listener, isPayload: true);
    } else if (key is Iterable<Object?>) {
      final keys = _uniqueKeys(key);
      if (_disposed) return;
      for (final k in keys) {
        _removeComplexKeyed(k, listener, isPayload: true);
      }
    } else {
      _removeComplexKeyed(key, listener, isPayload: true);
    }
  }

  /// Registers [listener] and returns an attached [ListenerSubscription] that
  /// removes only this registration when disposed.
  ListenerSubscription listen(
    NotificationCallback listener, {
    Object? key,
    NotificationPredicate? predicate,
  }) {
    if (_disposed) {
      return ListenerSubscription(listener: _noop, removeListener: _noopRemove)
        ..dispose();
    }
    final scopeKey = _freezeScopeKey(key);
    if (_disposed) {
      return ListenerSubscription(listener: _noop, removeListener: _noopRemove)
        ..dispose();
    }
    return ListenerSubscription(
      removeListener: (fn) => removeListener(fn, key: scopeKey),
      listener: listener,
    )..attach((fn) => addListener(fn, key: scopeKey, predicate: predicate));
  }

  /// Registers payload [listener] and returns an attached
  /// [ListenerSubscription] that removes only this registration when disposed.
  ListenerSubscription listenPayload(
    KeyValueCallback listener, {
    Object? key,
    NotificationPredicate? predicate,
  }) {
    if (_disposed) {
      return ListenerSubscription(listener: _noop, removeListener: _noopRemove)
        ..dispose();
    }
    final scopeKey = _freezeScopeKey(key);
    if (_disposed) {
      return ListenerSubscription(listener: _noop, removeListener: _noopRemove)
        ..dispose();
    }
    KeyValueCallback? target = listener;
    void wrapped(Object? k, Object? v) => target?.call(k, v);
    return ListenerSubscription(
      listener: _noop,
      removeListener: (_) {
        target = null;
        removePayloadListener(wrapped, key: scopeKey);
      },
    )..attach(
      (_) => addPayloadListener(wrapped, key: scopeKey, predicate: predicate),
    );
  }

  /// Notifies matching listeners and increments [changeVersion].
  ///
  /// Inside [applyConfigured] only [changeVersion] advances. Each matching
  /// listener runs at most once per call.
  @mustCallSuper
  void notifyListeners({Object? key, Object? value}) {
    if (_disposed) return;
    _changeVersion++;
    if (_configuring > 0) return;

    if (key == null) {
      _notifySlot(_global, _globalComplex, null, value);
    } else if (key is Iterable<Object?>) {
      if (key is List<Object?> &&
          _global == null &&
          _globalComplex == null &&
          _keyedComplex == null) {
        final keyed = _keyed;
        if (keyed == null || _tryNotifyPlainListKeys(key, keyed)) return;
      }
      final keys = _uniqueKeys(key);
      if (_disposed || keys.isEmpty) return;
      _notifyMultipleKeys(keys, value);
    } else {
      _notifySingleKey(key, value);
    }
  }

  /// Releases all listeners and stops any active delivery.
  ///
  /// Idempotent.
  @mustCallSuper
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _global = null;
    for (final entry in _globalComplex ?? const <_ComplexEntry>[]) {
      entry.active = false;
    }
    _globalComplex = null;
    for (final list in _keyedComplex?.values ?? const <List<_ComplexEntry>>[]) {
      for (final entry in list) {
        entry.active = false;
      }
    }
    _keyed = null;
    _keyedComplex = null;
    _hasTombstones = false;
    if (_notifyingDepth == 0) _errorHandler = null;
    _keyedMutationVersion++;
  }

  @pragma('vm:prefer-inline')
  void _notifySlot(
    Object? plain,
    List<_ComplexEntry>? complex,
    Object? deliveredKey,
    Object? value,
  ) {
    if (complex == null) {
      if (plain == null) return;
      _notifyingDepth++;
      try {
        _deliverPlain(plain, _plainEnd(plain), null);
      } finally {
        _exitNotify();
      }
      return;
    }
    final complexEnd = complex.length;
    if (plain == null) {
      final seen = complexEnd > 1 ? HashSet<Object>() : null;
      _notifyingDepth++;
      try {
        _deliverComplex(complex, complexEnd, deliveredKey, value, seen);
      } finally {
        _exitNotify();
      }
      return;
    }
    final plainEnd = _plainEnd(plain);
    final seen = HashSet<Object>();
    _notifyingDepth++;
    try {
      _deliverPlain(plain, plainEnd, seen);
      if (!_disposed) {
        _deliverComplex(complex, complexEnd, deliveredKey, value, seen);
      }
    } finally {
      _exitNotify();
    }
  }

  void _notifySingleKey(Object key, Object? value) {
    final kPlain = _keyed?[key];
    final kComplex = _keyedComplex?[key];
    final gPlain = _global;
    final gComplex = _globalComplex;

    if (gPlain == null && gComplex == null) {
      _notifySlot(kPlain, kComplex, key, value);
      return;
    }
    if (kPlain == null && kComplex == null) {
      _notifySlot(gPlain, gComplex, key, value);
      return;
    }

    // Zero-allocation fast path: 1 plain global + 1 plain keyed listener.
    if (gPlain is NotificationCallback &&
        kPlain is NotificationCallback &&
        gComplex == null &&
        kComplex == null) {
      final ver = _keyedMutationVersion;
      _notifyingDepth++;
      try {
        _invokeSimple(gPlain);
        if (!_disposed &&
            kPlain != gPlain &&
            (_keyedMutationVersion == ver ||
                _isKeyedSingleAlive(key, kPlain))) {
          _invokeSimple(kPlain);
        }
      } finally {
        _exitNotify();
      }
      return;
    }

    final gEnd = _plainEnd(gPlain);
    final gComplexEnd = gComplex?.length ?? 0;
    final kEnd = _plainEnd(kPlain);
    final kComplexEnd = kComplex?.length ?? 0;
    final seen = HashSet<Object>();
    final verBeforeNotify = _keyedMutationVersion;

    _notifyingDepth++;
    try {
      _deliverPlain(gPlain, gEnd, seen);
      if (gComplex != null && !_disposed) {
        _deliverComplex(gComplex, gComplexEnd, key, value, seen);
      }
      if (_disposed) return;
      _deliverKeyedPlain(
        key,
        kPlain,
        kEnd,
        seen,
        checkSingleAlive: _keyedMutationVersion != verBeforeNotify,
      );
      if (kComplex != null && !_disposed) {
        _deliverComplex(kComplex, kComplexEnd, key, value, seen);
      }
    } finally {
      _exitNotify();
    }
  }

  // Zero-allocation fast path for notifying up to 4 plain single-listener keys
  // when no global or complex keyed listeners are registered.
  bool _tryNotifyPlainListKeys(List<Object?> keys, Map<Object, Object> keyed) {
    final len = keys.length;
    if (len == 0) return true;
    if (len > 4) return false;

    Object? k1;
    Object? k2;
    Object? k3;
    NotificationCallback? c0;
    NotificationCallback? c1;
    NotificationCallback? c2;
    NotificationCallback? c3;
    var count = 0;

    final ver = _keyedMutationVersion;
    for (var i = 0; i < len; i++) {
      if (_disposed) return true;
      final k = keys[i];
      if (k == null) continue;
      final slot = keyed[k];
      if (_disposed) return true;
      if (_keyedMutationVersion != ver) return false;
      if (slot == null) continue;
      if (slot is! NotificationCallback) return false;
      switch (count++) {
        case 0:
          c0 = slot;
        case 1:
          k1 = k;
          c1 = slot;
        case 2:
          k2 = k;
          c2 = slot;
        case 3:
          k3 = k;
          c3 = slot;
      }
    }
    if (count == 0) return true;

    _notifyingDepth++;
    try {
      final ran0 = c0!;
      _invokeSimple(ran0);
      NotificationCallback? ran1;
      if (count > 1 &&
          !_disposed &&
          c1 != ran0 &&
          (_keyedMutationVersion == ver || _isKeyedSingleAlive(k1!, c1!))) {
        ran1 = c1;
        _invokeSimple(c1!);
      }
      NotificationCallback? ran2;
      if (count > 2 &&
          !_disposed &&
          c2 != ran0 &&
          c2 != ran1 &&
          (_keyedMutationVersion == ver || _isKeyedSingleAlive(k2!, c2!))) {
        ran2 = c2;
        _invokeSimple(c2!);
      }
      if (count > 3 &&
          !_disposed &&
          c3 != ran0 &&
          c3 != ran1 &&
          c3 != ran2 &&
          (_keyedMutationVersion == ver || _isKeyedSingleAlive(k3!, c3!))) {
        _invokeSimple(c3!);
      }
    } finally {
      _exitNotify();
    }
    return true;
  }

  void _notifyMultipleKeys(List<Object> keys, Object? value) {
    final verBeforeNotify = _keyedMutationVersion;
    final keyed = _keyed;
    final keyedComplex = _keyedComplex;
    final snaps = <(Object, Object?, int, List<_ComplexEntry>?, int)>[];
    var hasComplex = false;
    for (final k in keys) {
      if (_disposed) return;
      final plain = keyed?[k];
      final complex = keyedComplex?[k];
      if (plain == null && complex == null) continue;
      if (complex != null) hasComplex = true;
      snaps.add((k, plain, _plainEnd(plain), complex, complex?.length ?? 0));
    }
    if (_disposed) return;
    final gPlain = _global;
    final gEnd = _plainEnd(gPlain);
    final gComplex = _globalComplex;
    final gComplexEnd = gComplex?.length ?? 0;
    if (gComplex != null) hasComplex = true;
    if (gPlain == null && gComplex == null && snaps.isEmpty) return;

    final deliveredKeys = hasComplex
        ? UnmodifiableListView<Object>(keys)
        : keys;
    final seen = HashSet<Object>();
    _notifyingDepth++;
    try {
      _deliverPlain(gPlain, gEnd, seen);
      if (gComplex != null && !_disposed) {
        _deliverComplex(gComplex, gComplexEnd, deliveredKeys, value, seen);
      }
      for (final (k, plain, plainEnd, complex, complexEnd) in snaps) {
        if (_disposed) return;
        _deliverKeyedPlain(
          k,
          plain,
          plainEnd,
          seen,
          checkSingleAlive: _keyedMutationVersion != verBeforeNotify,
        );
        if (complex != null && !_disposed) {
          _deliverComplex(complex, complexEnd, deliveredKeys, value, seen);
        }
      }
    } finally {
      _exitNotify();
    }
  }

  @pragma('vm:prefer-inline')
  void _deliverPlain(Object? slot, int end, Set<Object>? seen) {
    if (slot is NotificationCallback) {
      if (seen == null || seen.add(slot)) _invokeSimple(slot);
      return;
    }
    final List<NotificationCallback?> list;
    if (slot is List<NotificationCallback?>) {
      list = slot;
    } else if (slot is _IndexedPlainListeners) {
      list = slot.list;
    } else {
      return;
    }
    final limit = end < list.length ? end : list.length;
    for (var i = 0; i < limit; i++) {
      if (_disposed) return;
      final cb = list[i];
      if (cb != null && (seen == null || seen.add(cb))) _invokeSimple(cb);
    }
  }

  @pragma('vm:prefer-inline')
  void _deliverKeyedPlain(
    Object key,
    Object? slot,
    int end,
    Set<Object>? seen, {
    required bool checkSingleAlive,
  }) {
    if (slot is NotificationCallback) {
      if ((!checkSingleAlive || _isKeyedSingleAlive(key, slot)) &&
          (seen == null || seen.add(slot))) {
        _invokeSimple(slot);
      }
      return;
    }
    _deliverPlain(slot, end, seen);
  }

  bool _isKeyedSingleAlive(Object key, NotificationCallback single) {
    final current = _keyed?[key];
    if (identical(current, single)) return true;
    if (current is List<NotificationCallback?>) {
      return current.isNotEmpty && identical(current[0], single);
    }
    if (current is _IndexedPlainListeners) {
      return current.contains(single);
    }
    return false;
  }

  @pragma('vm:prefer-inline')
  void _invokeSimple(NotificationCallback callback) {
    try {
      callback();
    } on Object catch (error, stack) {
      _reportError(error, stack);
    }
  }

  void _deliverComplex(
    List<_ComplexEntry> list,
    int end,
    Object? key,
    Object? value,
    Set<Object>? seen,
  ) {
    final limit = end < list.length ? end : list.length;
    for (var i = 0; i < limit; i++) {
      if (_disposed) return;
      final entry = list[i];
      if (!entry.active) continue;
      if (seen != null && seen.contains(entry.target)) continue;
      try {
        if (entry.predicate case final predicate?) {
          if (!predicate(key, value)) continue;
          if (_disposed) return;
          if (!entry.active) continue;
        }
        if (seen != null && !seen.add(entry.target)) continue;
        if (entry.payloadCallback case final fn?) {
          fn(key, value);
        } else {
          entry.voidCallback!();
        }
      } on Object catch (error, stack) {
        _reportError(error, stack);
      }
    }
  }

  void _reportError(Object error, StackTrace stack) {
    if (notificationErrorHandler case final handler?) {
      handler(error, stack);
    } else {
      Zone.current.handleUncaughtError(error, stack);
    }
  }

  @pragma('vm:prefer-inline')
  void _exitNotify() {
    if (--_notifyingDepth == 0) {
      if (_disposed) {
        _errorHandler = null;
        _hasTombstones = false;
      } else if (_hasTombstones) {
        _hasTombstones = false;
        _compactTombstones();
      }
    }
  }

  static const int _indexedPlainThreshold = 8;

  Object _addToPlainSlot(Object? slot, NotificationCallback listener) {
    switch (slot) {
      case null:
        return listener;
      case final NotificationCallback existing:
        return existing == listener
            ? existing
            : <NotificationCallback?>[existing, listener];
      case final List<NotificationCallback?> list:
        if (list.contains(listener)) return list;
        if (list.length >= _indexedPlainThreshold) {
          return _IndexedPlainListeners.fromList(list)..add(listener);
        }
        return list..add(listener);
      case final _IndexedPlainListeners indexed:
        indexed.add(listener);
        return indexed;
      default:
        return listener;
    }
  }

  (bool, Object?) _removeFromPlainSlot(
    Object? slot,
    NotificationCallback listener, {
    required bool tombstoneSingle,
  }) {
    if (slot is NotificationCallback) {
      if (slot != listener) return (false, slot);
      if (tombstoneSingle && _notifyingDepth > 0) {
        _hasTombstones = true;
        return (true, <NotificationCallback?>[null]);
      }
      return (true, null);
    }
    if (slot is _IndexedPlainListeners) {
      final removed = slot.remove(listener, notifying: _notifyingDepth > 0);
      if (!removed) return (false, slot);
      if (_notifyingDepth > 0) {
        _hasTombstones = true;
        return (true, slot);
      }
      if (slot.liveCount == 0) return (true, null);
      if (slot.liveCount == 1) {
        return (true, slot.index.keys.first);
      }
      return (true, slot);
    }
    if (slot is! List<NotificationCallback?>) return (false, slot);
    final index = slot.indexOf(listener);
    if (index == -1) return (false, slot);
    if (_notifyingDepth > 0) {
      slot[index] = null;
      _hasTombstones = true;
      return (true, slot);
    }
    slot.removeAt(index);
    if (slot.isEmpty) return (true, null);
    return (true, slot.length == 1 ? slot[0] : slot);
  }

  void _addKeyedVoid(Object key, NotificationCallback listener) {
    final prev = _keyed?[key];
    if (prev is NotificationCallback && prev == listener) return;
    if (prev is _IndexedPlainListeners) {
      if (prev.add(listener)) _keyedMutationVersion++;
      return;
    }
    if (prev is List<NotificationCallback?>) {
      if (prev.contains(listener)) return;
      if (prev.length >= _indexedPlainThreshold) {
        _keyed![key] = _IndexedPlainListeners.fromList(prev)..add(listener);
      } else {
        prev.add(listener);
      }
      _keyedMutationVersion++;
      return;
    }
    (_keyed ??= <Object, Object>{})[key] = prev is NotificationCallback
        ? <NotificationCallback?>[prev, listener]
        : listener;
    _keyedMutationVersion++;
  }

  void _removeKeyedVoid(Object key, NotificationCallback listener) {
    if (_keyed case final map?) {
      final slot = map[key];
      if (slot != null) {
        final (removed, next) = _removeFromPlainSlot(
          slot,
          listener,
          tombstoneSingle: true,
        );
        if (removed) {
          if (!identical(next, slot)) {
            if (next == null) {
              map.remove(key);
              if (map.isEmpty) _keyed = null;
            } else {
              map[key] = next;
            }
          }
          _keyedMutationVersion++;
          return;
        }
      }
    }
    _removeComplexKeyed(key, listener, isPayload: false);
  }

  void _addComplex(
    Object target,
    Object? key,
    NotificationPredicate? predicate, {
    NotificationCallback? voidCallback,
    KeyValueCallback? payloadCallback,
  }) {
    final token = ++_nextToken;
    void append(List<_ComplexEntry> list) {
      if (predicate == null) {
        for (final e in list) {
          if (e.active &&
              e.predicate == null &&
              e.target == target &&
              (payloadCallback != null) == (e.payloadCallback != null)) {
            return;
          }
        }
      } else if (list.isNotEmpty && list.last.token == token) {
        return;
      }
      list.add(
        _ComplexEntry(
          target: target,
          predicate: predicate,
          token: token,
          voidCallback: voidCallback,
          payloadCallback: payloadCallback,
        ),
      );
    }

    if (key == null) {
      append(_globalComplex ??= <_ComplexEntry>[]);
    } else if (key is Iterable<Object?>) {
      final keys = _uniqueKeys(key);
      if (_disposed) return;
      for (final k in keys) {
        append(
          (_keyedComplex ??= <Object, List<_ComplexEntry>>{}).putIfAbsent(
            k,
            () => <_ComplexEntry>[],
          ),
        );
      }
    } else {
      append(
        (_keyedComplex ??= <Object, List<_ComplexEntry>>{}).putIfAbsent(
          key,
          () => <_ComplexEntry>[],
        ),
      );
    }
  }

  void _removeComplexGlobal(Object target, {required bool isPayload}) {
    _removeComplex(_globalComplex, target, isPayload: isPayload);
    if (_notifyingDepth == 0 && (_globalComplex?.isEmpty ?? false)) {
      _globalComplex = null;
    }
  }

  void _removeComplexKeyed(
    Object key,
    Object target, {
    required bool isPayload,
  }) {
    final map = _keyedComplex;
    if (map == null) return;
    final list = map[key];
    if (list == null) return;
    if (!_removeComplex(list, target, isPayload: isPayload)) return;
    if (_notifyingDepth == 0 && list.isEmpty) {
      map.remove(key);
      if (map.isEmpty) _keyedComplex = null;
    }
  }

  bool _removeComplex(
    List<_ComplexEntry>? list,
    Object target, {
    required bool isPayload,
  }) {
    if (list == null) return false;
    for (var i = 0; i < list.length; i++) {
      final e = list[i];
      if (!e.active ||
          (e.payloadCallback != null) != isPayload ||
          e.target != target) {
        continue;
      }
      e.active = false;
      if (_notifyingDepth > 0) {
        _hasTombstones = true;
      } else {
        list.removeAt(i);
      }
      return true;
    }
    return false;
  }

  void _compactTombstones() {
    _global = _compactPlainSlot(_global);
    if (_globalComplex case final complex?) {
      complex.removeWhere((e) => !e.active);
      if (complex.isEmpty) _globalComplex = null;
    }
    if (_keyed case final keyed?) {
      List<Object>? empty;
      List<(Object, NotificationCallback)>? single;
      for (final MapEntry(:key, :value) in keyed.entries) {
        final compacted = _compactPlainSlot(value);
        if (compacted == null) {
          (empty ??= []).add(key);
        } else if (!identical(compacted, value)) {
          (single ??= []).add((key, compacted as NotificationCallback));
        }
      }
      if (empty != null) empty.forEach(keyed.remove);
      if (single != null) {
        for (final (k, cb) in single) {
          keyed[k] = cb;
        }
      }
      if (empty != null || single != null) _keyedMutationVersion++;
      if (keyed.isEmpty) _keyed = null;
    }
    if (_keyedComplex case final keyedComplex?) {
      List<Object>? empty;
      for (final MapEntry(:key, :value) in keyedComplex.entries) {
        value.removeWhere((e) => !e.active);
        if (value.isEmpty) (empty ??= []).add(key);
      }
      if (empty != null) empty.forEach(keyedComplex.remove);
      if (keyedComplex.isEmpty) _keyedComplex = null;
    }
  }

  static Object? _compactPlainSlot(Object? slot) {
    if (slot is _IndexedPlainListeners) {
      slot.compact();
      if (slot.liveCount == 0) return null;
      if (slot.liveCount == 1) return slot.index.keys.first;
      return slot;
    }
    if (slot is! List<NotificationCallback?>) return slot;
    slot.removeWhere((e) => e == null);
    if (slot.isEmpty) return null;
    return slot.length == 1 ? slot[0] : slot;
  }

  static int _plainEnd(Object? slot) => switch (slot) {
    final List<NotificationCallback?> list => list.length,
    final _IndexedPlainListeners indexed => indexed.list.length,
    _ => 0,
  };

  int _plainCount(Object? slot) => switch (slot) {
    null => 0,
    NotificationCallback() => 1,
    final List<NotificationCallback?> list =>
      _hasTombstones ? list.where((e) => e != null).length : list.length,
    final _IndexedPlainListeners indexed => indexed.liveCount,
    _ => 0,
  };

  int _complexCount(List<_ComplexEntry>? list) => list == null
      ? 0
      : (_hasTombstones ? list.where((e) => e.active).length : list.length);

  static Object? _freezeScopeKey(Object? key) =>
      key is Iterable<Object?> ? <Object>[for (final k in key) ?k] : key;

  static List<Object> _uniqueKeys(Iterable<Object?> keys) {
    final result = <Object>[];
    HashSet<Object>? seen;
    for (final k in keys) {
      if (k == null) continue;
      final len = result.length;
      if (len == 0) {
        result.add(k);
      } else if (len <= 4 && seen == null) {
        var dup = false;
        for (var i = 0; i < len; i++) {
          if (result[i] == k) {
            dup = true;
            break;
          }
        }
        if (!dup) result.add(k);
      } else {
        seen ??= HashSet<Object>.of(result);
        if (seen.add(k)) result.add(k);
      }
    }
    return result;
  }
}

/// A pure-Dart [Controller] holding a single value [T] with equality-based
/// change detection and previous-value history.
///
/// Updates are ignored when the next value equals [value] (using `==`) or after
/// [dispose] has been called. [hasPreviousValue] distinguishes an unset history
/// from a prior `null` value. Silent updates (`notify: false`) still record
/// [previousValue]. Disposal freezes the last value and history.
///
/// ```dart
/// final counter = ValueController<int>(0);
/// final unsubscribe = counter.addValueListener((v) => print('Value: $v'));
///
/// counter.value = 1; // notifies
/// counter.value = 1; // equal, no notification
/// assert(counter.previousValue == 0);
///
/// unsubscribe();
/// counter.dispose();
/// ```
///
/// See also:
///
/// * [Controller], which provides the base notification mechanism.
/// * [ValueState], which holds the underlying notification-free state.
class ValueController<T> extends Controller implements ValueListenable<T> {
  /// Creates a [ValueController] initialized with [value] and an optional
  /// notification error boundary [onError].
  ValueController(T value, {NotificationErrorHandler? onError})
    : _state = ValueState(value) {
    _errorHandler = onError;
  }

  final ValueState<T> _state;

  /// The current stored value.
  ///
  /// Assigning a new value delegates to [update] and notifies listeners when
  /// equality changes.
  @override
  T get value => _state.value;

  set value(T value) => update(value);

  /// The value preceding the most recent successful update, or `null` if no
  /// update has occurred or the previous value was `null`.
  T? get previousValue => _state.previousValue;

  /// Whether any successful update has captured a previous value.
  bool get hasPreviousValue => _state.hasPreviousValue;

  /// Drops any retained [previousValue] reference so it can be garbage
  /// collected.
  void clearPreviousValue() => _state.clearPreviousValue();

  /// Registers a strongly typed [listener] for value updates and returns an
  /// idempotent cancellation callback.
  ///
  /// Optional [key] and [predicate] filter which notifications trigger
  /// [listener]. Returns a no-op callback if [isDisposed] is `true`.
  void Function() addValueListener(
    void Function(T value) listener, {
    Object? key,
    NotificationPredicate? predicate,
  }) {
    if (isDisposed) return _noop;
    return listen(
      () => listener(_state.value),
      key: key,
      predicate: predicate,
    ).dispose;
  }

  /// Applies [value] when unequal to the current value, optionally suppressing
  /// notification when [notify] is `false`.
  ///
  /// Returns `false` when [value] equals the current value or when this
  /// controller is disposed. Successful updates notify keyed (via [key]) and
  /// global listeners with the new value by default. If equality disposes this
  /// controller or performs a nested successful update, the outer update
  /// returns `false` without overwriting that newer state. Equality errors
  /// propagate without applying the outer update.
  bool update(T value, {bool notify = true, Object? key}) {
    if (isDisposed || !_state.update(value)) return false;
    if (notify) super.notifyListeners(key: key, value: _state.value);
    return true;
  }

  /// Invalidates active equality checks, freezes value and history updates,
  /// and releases all registered listeners.
  ///
  /// Calling [dispose] more than once is safe and has no effect.
  @override
  void dispose() {
    if (isDisposed) return;
    _state.invalidatePendingUpdates();
    super.dispose();
  }

  /// Notifies listeners using [value], or [ValueController.value] when [value]
  /// is omitted or `null`.
  ///
  /// On a nullable `ValueController<T?>`, assigning `value = null` or calling
  /// [update] broadcasts an explicit `null` value change.
  @override
  void notifyListeners({Object? key, Object? value}) {
    super.notifyListeners(
      key: key,
      value: value ?? _state.value,
    );
  }
}

void _noop() {}
void _noopRemove(void Function() _) {}

final class _ComplexEntry {
  _ComplexEntry({
    required this.target,
    required this.predicate,
    required this.token,
    this.voidCallback,
    this.payloadCallback,
  });

  final Object target;
  final NotificationPredicate? predicate;
  final int token;
  final NotificationCallback? voidCallback;
  final KeyValueCallback? payloadCallback;
  bool active = true;
}

final class _IndexedPlainListeners {
  _IndexedPlainListeners.fromList(List<NotificationCallback?> initial)
    : list = initial,
      index = HashMap<NotificationCallback, int>() {
    for (var i = 0; i < initial.length; i++) {
      final cb = initial[i];
      if (cb != null) {
        index[cb] = i;
      } else {
        deadCount++;
      }
    }
  }

  final List<NotificationCallback?> list;
  final HashMap<NotificationCallback, int> index;
  int deadCount = 0;

  int get liveCount => index.length;

  bool contains(NotificationCallback listener) => index.containsKey(listener);

  bool add(NotificationCallback listener) {
    if (index.containsKey(listener)) return false;
    index[listener] = list.length;
    list.add(listener);
    return true;
  }

  bool remove(NotificationCallback listener, {required bool notifying}) {
    final i = index.remove(listener);
    if (i == null) return false;
    list[i] = null;
    deadCount++;
    if (!notifying && deadCount * 2 >= list.length) {
      compact();
    }
    return true;
  }

  void compact() {
    if (deadCount == 0) return;
    var write = 0;
    for (var read = 0; read < list.length; read++) {
      final cb = list[read];
      if (cb != null) {
        if (write != read) {
          list[write] = cb;
          index[cb] = write;
        }
        write++;
      }
    }
    list.length = write;
    deadCount = 0;
  }
}
