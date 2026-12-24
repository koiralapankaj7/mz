# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed

- **Breaking**: works with analyzer 13.1 and 14, and needs Dart 3.11.5.
- `dispose_notifier`, `remove_listener` and `duplicate_listener` follow an object
  through local variables, helper methods, parameters and collections instead of
  comparing how it is spelled. They report leaks that they missed, and no longer
  report objects that are disposed or listeners that are removed under another
  name.

### Fixed

- `dispose_notifier` and `remove_listener` know `AnimationController` and the
  controllers of the `mz_*` packages and of `collection_view`, fields that are
  created in `initState` or with `??=`, lists and maps of controllers, listeners
  written in place, and an `addListener` inside `build`. A `dispose` or
  `removeListener` of another object no longer counts.
- They no longer report what a static `of` or `maybeOf` returns, objects handed to
  the base class to own, loops that dispose a list, a listener on a notifier that
  the same `State` disposes, and what `deactivate` cleans up. Listeners in
  collections that a class inherits are found too.
- `duplicate_listener` reports a listener that is added again when only one of the
  two is removed. It looks at closures, `try` blocks and loops on their own.
- The quick fixes write code that compiles: with `?.` for a nullable field, with a
  loop for a list, before a final `return` or `throw`, and in a `dispose()` written
  with an arrow. They keep the code around them, also when it is on one line, and
  are offered only where the object can be reached.
- `controller_listen_in_callback` checks every static `of` and `maybeOf` with a
  `listen` parameter, and no longer reports lookups in `didChangeDependencies`,
  getters, methods that build widgets, and `map` calls inside `build`.
- `// ignore` comments work with the prefix `mz_lints/` as well.
- Methods that call each other many times no longer make the analysis hang.

### Documentation

- The README describes what each rule reports now, and the versions it needs.

## [0.1.0] - 2026-01-14

### Added

#### New Lint Rule: `duplicate_listener`

Detects when the same listener is added multiple times without being removed first.

```dart
// BAD - Listener added twice
void initState() {
  super.initState();
  controller.addListener(_onChange);
  _setup();
}

void _setup() {
  controller.addListener(_onChange); // LINT: duplicate listener
}

// GOOD - Remove before re-adding
void didUpdateWidget(oldWidget) {
  super.didUpdateWidget(oldWidget);
  oldWidget.controller.removeListener(_onChange);
  widget.controller.addListener(_onChange); // OK
}
```

**Features:**
- Counter-based execution simulation for accurate detection
- Call graph analysis to track listeners across methods
- Detects duplicates in `initState`, `didChangeDependencies`, `didUpdateWidget`
- Skips dead code (private methods never called)
- Quick fix available to add `removeListener` call

### Improved

#### `remove_listener` Rule Enhancements

- **Transitive method tracing**: Now detects listeners added/removed in helper methods
  ```dart
  void initState() {
    _setupListeners(); // Now correctly traced
  }

  void _setupListeners() {
    widget.counter.addListener(_onChange); // Detected!
  }
  ```

#### Performance Optimizations

- **Single-pass AST collection**: Combined visitor collects listener operations and method calls in one traversal
- **Lazy `IgnoreInfo` evaluation**: Comment parsing deferred until violations need reporting
- **Pre-indexed data structures**: Operations indexed by method name for O(1) lookup
- **Pre-computed event sorting**: Events sorted once per method, not during simulation
- Reduced memory allocations and visitor instantiations

## [0.0.1] - 2026-01-09

### Added

- Initial release
- `dispose_notifier` lint rule - ensures ChangeNotifier instances are disposed in State classes
- `remove_listener` lint rule - ensures listeners are removed in dispose method
- `controller_listen_in_callback` lint rule - warns about Controller lookups without `listen: false`
- Quick fixes for all lint rules
- Support for `// ignore_for_file:` and `// ignore:` comments to suppress rules
- 100% test coverage on all lint rules

[0.1.0]: https://github.com/koiralapankaj7/mz_core/releases/tag/mz_lints-v0.1.0
[0.0.1]: https://github.com/koiralapankaj7/mz_core/releases/tag/mz_lints-v0.0.1
