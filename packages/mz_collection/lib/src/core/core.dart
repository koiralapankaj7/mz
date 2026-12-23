// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

/// {@template mz_collection.core_library}
/// Core pure-Dart primitives for change notification, transformation locality,
/// and tri-state operations.
///
/// Provides [ChangeListenable], [ChangeListener], [ValueListener],
/// [TransformSource], and [Tristate] used across [FilterManager],
/// [SortManager], [GroupManager], [SelectionManager], and
/// [CollectionController].
///
/// See also:
///
/// * [ChangeListenable], which provides pure-Dart change notifications.
/// * [ChangeListener], which defines the zero-argument listener signature.
/// * [ValueListener], which defines the typed-value listener signature.
/// * [TransformSource], which controls local, remote, or combined execution.
/// * [Tristate], which represents explicit yes, no, or toggle intent.
/// {@endtemplate}
///
/// @docImport '../controller/collection_controller.dart';
/// @docImport '../query/filter_manager.dart';
/// @docImport '../query/group_manager.dart';
/// @docImport '../query/sort_manager.dart';
/// @docImport '../selection/selection_manager.dart';
library;

import 'dart:async';

import 'package:listen/listen.dart' as listen;
import 'package:meta/meta.dart';

// ============================================================================
// ChangeListener Types
// ============================================================================

/// {@template mz_collection.listener}
/// A function type for generic listeners without arguments.
///
/// Used by [ChangeListenable] for simple change notifications.
/// {@endtemplate}
typedef ChangeListener = void Function();

/// {@template mz_collection.value_listener}
/// A function type for listening to value changes.
///
/// Called with the changed [value] when a filter's state changes.
/// {@endtemplate}
typedef ValueListener<T> = void Function(T value);

// ============================================================================
// ChangeListenable
// ============================================================================

/// {@template mz_collection.listenable}
/// Pure-Dart mixin providing change notifications without a Flutter dependency.
///
/// Implements `Listenable` (`addListener` and `removeListener`) alongside
/// [addChangeListener], [removeChangeListener], and [notifyChanged].
/// Subclasses can override [notifyChanged] (calling `super.notifyChanged()`)
/// to forward notifications to another notification system.
///
/// When multiple listeners are registered, [notifyChanged] iterates over a
/// snapshot copy so listeners can safely add or remove other listeners during
/// notification.
///
/// ```dart
/// class Counter with ChangeListenable {
///   int _count = 0;
///   int get count => _count;
///
///   void increment() {
///     _count++;
///     notifyChanged();
///   }
/// }
///
/// final counter = Counter();
/// counter.addChangeListener(() => print('Count: ${counter.count}'));
/// counter.increment(); // Prints: Count: 1
/// counter.close();
/// ```
///
/// See also:
///
/// * [Filter], which notifies listeners when filter values change.
/// * [FilterManager], which aggregates notifications across filters.
/// {@endtemplate}
mixin ChangeListenable implements listen.Listenable {
  final _listeners = <ChangeListener>[];
  final _lifecycle = _OwnerLifecycle();

  /// Whether the owner has permanently released its resources.
  bool get isDisposed => _lifecycle.closed;

  /// Rejects writes/registrations before they mutate a closed owner.
  @protected
  void ensureActive() {
    if (_lifecycle.closed) throw StateError('$runtimeType is disposed');
  }

  /// {@template mz_collection.listenable_add_change_listener}
  /// Registers a [listener] to be called when this object changes.
  ///
  /// The same listener can be added multiple times and will be called
  /// once for each registration.
  /// {@endtemplate}
  @override
  void addListener(ChangeListener listener) {
    ensureActive();
    _listeners.add(listener);
  }

  /// {@template mz_collection.listenable_remove_change_listener}
  /// Removes a previously registered [listener].
  ///
  /// If the listener was added multiple times, only the first occurrence
  /// is removed. Returns silently if the listener was not registered.
  /// {@endtemplate}
  @override
  void removeListener(ChangeListener listener) {
    if (_listeners.remove(listener)) {
      _lifecycle.removals++;
    }
  }

  /// {@macro mz_collection.listenable_add_change_listener}
  void addChangeListener(ChangeListener listener) => addListener(listener);

  /// {@macro mz_collection.listenable_remove_change_listener}
  void removeChangeListener(ChangeListener listener) =>
      removeListener(listener);

  /// {@template mz_collection.listenable_notify_changed}
  /// Notifies all registered listeners that this object has changed.
  ///
  /// When a single listener is registered, calls it directly without copying.
  /// When multiple listeners are registered, iterates over a snapshot so
  /// concurrent additions and removals remain safe. Subclasses overriding this
  /// method must call `super.notifyChanged()`.
  /// {@endtemplate}
  @protected
  @mustCallSuper
  void notifyChanged() {
    if (_lifecycle.closed) return;
    _lifecycle.changeVersion++;
    if (_lifecycle.configuring > 0) return;
    _lifecycle.toldVersion = _lifecycle.changeVersion;
    final count = _listeners.length;
    if (count == 0) return;
    if (count == 1) {
      // Single listener - call directly without copy
      try {
        _listeners[0]();
      } on Object catch (error, stackTrace) {
        Zone.current.handleUncaughtError(error, stackTrace);
      }
      return;
    }
    // Multiple listeners - snapshot to handle concurrent modification.
    // Re-check closure and live registration if any removal happened mid-loop
    // so removed or disposed listeners are never invoked.
    final snapshot = List<ChangeListener>.of(_listeners);
    final initialRemovals = _lifecycle.removals;
    Set<int>? skipped;
    for (var i = 0; i < snapshot.length; i++) {
      if (_lifecycle.closed) return;
      final listener = snapshot[i];
      if (_lifecycle.removals != initialRemovals) {
        var live = 0;
        for (var j = 0; j < _listeners.length; j++) {
          if (_listeners[j] == listener) live++;
        }
        var alreadyFired = 0;
        for (var j = 0; j < i; j++) {
          if (snapshot[j] == listener && !(skipped?.contains(j) ?? false)) {
            alreadyFired++;
          }
        }
        if (live <= alreadyFired) {
          (skipped ??= <int>{}).add(i);
          continue;
        }
      }
      try {
        listener();
      } on Object catch (error, stackTrace) {
        Zone.current.handleUncaughtError(error, stackTrace);
      }
    }
  }

  /// Monotonic counter incremented on every [notifyChanged] call, including
  /// changes performed inside [applyConfigured] that suppress listener
  /// notifications.
  ///
  /// Readers that inspect state synchronously during build without relying on
  /// listener callbacks can compare this value against their last-read version.
  int get changeVersion => _lifecycle.changeVersion;

  /// The [changeVersion] of the most recent change delivered to listeners.
  ///
  /// Equal to [changeVersion] unless a change has been configured silently via
  /// [applyConfigured] since the last listener notification.
  int get toldVersion => _lifecycle.toldVersion;

  /// Whether an [applyConfigured] call is currently executing.
  bool get isConfiguring => _lifecycle.configuring > 0;

  /// Runs [changes] silently as configured state without notifying listeners.
  ///
  /// State mutations take effect immediately and advance [changeVersion], while
  /// [toldVersion] remains unchanged and listeners are not notified. Calls may
  /// nest. Returns the value returned by [changes].
  R applyConfigured<R>(R Function() changes) {
    _lifecycle.configuring++;
    try {
      return changes();
    } finally {
      _lifecycle.configuring--;
    }
  }

  /// {@template mz_collection.listenable_has_listeners}
  /// Whether this object currently has any registered listeners.
  /// {@endtemplate}
  bool get hasListeners => _listeners.isNotEmpty;

  /// {@template mz_collection.listenable_dispose}
  /// Detaches all registered listeners without permanently closing this object.
  ///
  /// For terminal cleanup that rejects subsequent writes and listener
  /// registrations, [close] permanently marks this object as disposed.
  /// {@endtemplate}
  void dispose() {
    if (_listeners.isNotEmpty) {
      _listeners.clear();
      _lifecycle.removals++;
    }
  }

  /// Permanently closes this object and releases listeners via [dispose].
  ///
  /// Idempotent when called more than once. Subsequent writes and listener
  /// registrations throw a [StateError]; reads and listener removals remain
  /// permitted.
  void close() {
    if (_lifecycle.closed) return;
    _lifecycle.closed = true;
    dispose();
  }
}

// ============================================================================
// Transform Source
// ============================================================================

/// {@template mz_collection.transform_source}
/// Execution location for a filter, sort, or search transformation.
///
/// Controls whether a [CollectionController] applies a transformation locally,
/// forwards its parameters to a remote data source, or does both:
///
/// * [TransformSource.local] — processed client-side only.
/// * [TransformSource.remote] — forwarded to the remote loader only.
/// * [TransformSource.combined] — applied both locally and remotely.
///
/// ```dart
/// final statusFilter = Filter<Task, String>(
///   id: 'status',
///   test: (task, status) => task.status == status,
///   source: TransformSource.local,
/// );
///
/// final remoteSearch = SearchFilter<Task>.remote(id: 'search');
/// ```
/// {@endtemplate}
enum TransformSource {
  /// {@template mz_collection.transform_source_local}
  /// Transformation applied client-side only.
  ///
  /// Local filter and sort callbacks process items in memory; no parameters
  /// are sent to a remote data source.
  /// {@endtemplate}
  local,

  /// {@template mz_collection.transform_source_remote}
  /// Transformation handled server-side only.
  ///
  /// Local filter and sort passes leave items unchanged while parameters are
  /// forwarded to the remote data source.
  /// {@endtemplate}
  remote,

  /// {@template mz_collection.transform_source_combined}
  /// Transformation applied both client-side and server-side.
  ///
  /// Items are processed locally and query parameters are also sent to the
  /// remote data source.
  /// {@endtemplate}
  combined,
}

// ============================================================================
// Tristate
// ============================================================================

/// Three-state intent representing an explicit `true`, an explicit `false`, or
/// a toggle of the current boolean state.
///
/// ```dart
/// selection.select('item-1', state: Tristate.yes);
/// selection.select('item-1', state: Tristate.no);
/// selection.select('item-1', state: Tristate.toggle);
/// ```
///
/// See also:
///
/// * [TriStateX.resolve], which resolves a [Tristate] against a current
///   boolean value.
/// * [TriStateBoolX.toTristate], which converts a nullable `bool` to a
///   [Tristate].
enum Tristate {
  /// Explicit `true`, selected, or active state.
  yes,

  /// Explicit `false`, unselected, or inactive state.
  no,

  /// Toggle intent that inverts the current state.
  toggle,
}

/// Resolution helpers on [Tristate].
extension TriStateX on Tristate {
  /// Resolves this [Tristate] to a concrete `bool` given the current [value].
  ///
  /// Returns `true` for [Tristate.yes], `false` for [Tristate.no], and the
  /// negation of `value ?? false` for [Tristate.toggle].
  ///
  /// ```dart
  /// final next = Tristate.toggle.resolve(true); // false
  /// ```
  bool resolve(bool? value) => switch (this) {
    Tristate.yes => true,
    Tristate.no => false,
    Tristate.toggle => !(value ?? false),
  };
}

/// Conversion helpers from nullable `bool` to [Tristate].
extension TriStateBoolX on bool? {
  /// The [Tristate] corresponding to this nullable boolean.
  ///
  /// Returns [Tristate.yes] when `this == true`, and [Tristate.no] when
  /// `this` is `false` or `null`.
  ///
  /// ```dart
  /// const bool? selected = true;
  /// final state = selected.toTristate; // Tristate.yes
  /// ```
  Tristate get toTristate => (this ?? false) ? Tristate.yes : Tristate.no;
}

class _OwnerLifecycle {
  bool closed = false;

  // Backing store for ChangeListenable.changeVersion.
  int changeVersion = 0;

  // Backing store for ChangeListenable.toldVersion.
  int toldVersion = 0;

  // Count of active nested ChangeListenable.applyConfigured calls.
  int configuring = 0;

  // Monotonic counter incremented when listeners are removed or cleared.
  int removals = 0;
}
