# Controllers & Keyed Notifications

Import `package:mz_core/mz_core.dart`.

## `Controller` (`mixin class Controller implements Listenable`)

`Controller` can be instantiated directly (`Controller()`, `Controller.withErrorHandler(onError)`), extended, or mixed in.

### Two Type-Safe Callback Shapes

- **Void callbacks (`NotificationCallback = void Function()`)**:
  - `addListener(NotificationCallback listener, {Object? key, NotificationPredicate? predicate})`
  - `removeListener(NotificationCallback listener, {Object? key})`
  - `ListenerSubscription listen(NotificationCallback listener, {Object? key, NotificationPredicate? predicate})`
- **Payload callbacks (`KeyValueCallback = void Function(Object? key, Object? value)`)**:
  - `addPayloadListener(KeyValueCallback listener, {Object? key, NotificationPredicate? predicate})`
  - `removePayloadListener(KeyValueCallback listener, {Object? key})`
  - `ListenerSubscription listenPayload(KeyValueCallback listener, {Object? key, NotificationPredicate? predicate})`

### Storage, Routing & Delivery Semantics

- **Zero-allocation steady state**: plain global and keyed `NotificationCallback` slots store a single callback directly (zero list allocation) and upgrade to a list at 2+ listeners. Payload and predicate-filtered listeners live in lazy side tables that stay `null` unless used.
- **Global, keyed & multi-key routing**: `key:` accepts `null` (global), a single key, or a flat `Iterable<Object?>` of keys (non-null elements deduplicated). Global listeners run on every `notifyListeners(...)` call, including keyed notifications.
- **Deduplication**: plain callbacks (without `predicate`) deduplicate per scope (global or a specific key). Within a single `notifyListeners({String? debugKey, Object? key, Object? value})` call, a listener matching multiple notified keys — or both global and a notified key — runs at most once.
- **Predicates**: `predicate: (Object? key, Object? value) => bool` (`NotificationPredicate`) filters delivery dynamically before invocation.
- **Subscription handles**: `listen(...)` and `listenPayload(...)` freeze the scope key snapshot and return an attached `ListenerSubscription` whose `dispose()` removes only that registration (returns an already-disposed subscription if the controller is already disposed).
- **Introspection**: `hasListeners`, `globalListenersCount`, `keyedListenersCount(Object key)`, `isDisposed`, `changeVersion`, `isConfiguring`.
- **Configured writes**: `applyConfigured<R>(R Function() changes)` increments `changeVersion` on every `notifyListeners` inside `changes` without notifying listeners.
- **Error isolation**: throwing listeners or predicates never abort delivery to remaining listeners. Set an error boundary via `Controller.withErrorHandler(onError)` or protected `notificationErrorHandler` (defaults to `Zone.current.handleUncaughtError`).
- **Reentrant & disposal safety**: removals during active dispatch take effect immediately (compacted once the outermost notification exits); additions apply to subsequent notifications; `dispose()` clears all listeners and halts delivery immediately.

## `ValueController<T>`

Extends `Controller` and implements `ValueListenable<T>`:

- Constructor: `ValueController(T value, {NotificationErrorHandler? onError})`.
- `value` getter & setter (skips write and notification when `newValue == value`).
- `bool update(T value, {bool notify = true, Object? key})`: applies a changed value, optionally suppressing notification or targeting `key:`. Returns `false` if equal, disposed, or invalidated by a nested update/disposal during `operator ==`.
- `previousValue`, `hasPreviousValue` (distinguishes "never updated" from "previous value was `null`"), and `clearPreviousValue()`.
- `void Function() addValueListener(void Function(T value) listener, {Object? key, NotificationPredicate? predicate})` returns an idempotent unsubscribe callback.
- `dispose()` invalidates active equality checks and freezes the last value and history.

## `ValueState<T>`

Lightweight standalone value + previous-value tracker (`final class ValueState<T>`) for custom owners without `Controller`. Supports `value`, `previousValue`, `hasPreviousValue`, `update(next)`, `clearPreviousValue()`, and `invalidatePendingUpdates()`.
