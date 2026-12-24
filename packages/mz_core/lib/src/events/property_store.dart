/// Shares `_recordState`, `_clearStateRecords` and `_recordedState` with the
/// engine: the states that only the engine records and its logger reads.
part of 'event_engine.dart';

/// {@template mz_core.PropertyStore}
/// A mixin for storing arbitrary key-value properties on events.
///
/// This allows attaching metadata to events that can be accessed during
/// processing or logging without modifying the event's type signature.
///
/// ## Basic Usage
///
/// Attach metadata to events:
///
/// ```dart
/// class MyEvent extends BaseEvent<AppState> {
///   @override
///   FutureOr<void> buildAction(EventManager<AppState> manager) {
///     // Store metadata during execution
///     addProperty('startTime', DateTime.now());
///     addProperty('userId', currentUser.id);
///
///     // ... perform action ...
///
///     addProperty('endTime', DateTime.now());
///   }
/// }
///
/// // Access properties later
/// final startTime = event.getProperty('startTime') as DateTime;
/// ```
///
/// In debug builds the event manager also records each [EventState] an event
/// reaches, by its state key (such as [EventStart.key]). Those records are
/// kept apart from user-defined properties: they never replace a property with
/// the same key and are not returned by [getProperties]. [getProperty] falls
/// back to them only for a key that has not been set.
///
/// See also:
///
/// * [BaseEvent], which mixes in [PropertyStore] for metadata attachment.
/// * [EventLogger], which can read event properties during logging.
/// {@endtemplate}
mixin PropertyStore {
  Map<String, dynamic>? _properties;
  Map<String, EventState>? _stateRecords;

  void _recordState(EventState state) =>
      (_stateRecords ??= <String, EventState>{})[state.name] = state;

  void _clearStateRecords() => _stateRecords?.clear();

  EventState? _recordedState(String key) => _stateRecords?[key];

  /// Adds or updates a property with the given key and value.
  void addProperty(String key, dynamic value) {
    (_properties ??= <String, dynamic>{})[key] = value;
  }

  /// Removes a property by key.
  void removeProperty(String key) => _properties?.remove(key);

  /// Removes multiple properties by their keys.
  void removeProperties(Iterable<String> keys) {
    final properties = _properties;
    if (properties != null) keys.forEach(properties.remove);
  }

  /// Returns a property value by key, or `null` if not found.
  ///
  /// A key that has not been set falls back to the debug-only state record with
  /// that key, if any.
  dynamic getProperty(String key) {
    final properties = _properties;
    if (properties != null && properties.containsKey(key)) {
      return properties[key];
    }
    return _stateRecords?[key];
  }

  /// Returns an unmodifiable snapshot of all property values (without the
  /// debug-only state records).
  Iterable<dynamic> getProperties() {
    final properties = _properties;
    if (properties == null || properties.isEmpty) return const <dynamic>[];
    return List<dynamic>.unmodifiable(properties.values);
  }

  /// Clears all stored properties (the debug-only state records stay).
  void clearProperties() {
    _properties?.clear();
  }
}
