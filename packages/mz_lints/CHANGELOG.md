# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed

- `dispose_notifier`, `remove_listener` and `duplicate_listener` follow an object
  through local variables, helper methods, parameters and collections instead of
  comparing how it is spelled. They report leaks that they missed, and no longer
  report objects that are disposed or listeners that are removed under another
  name.

### Fixed

- **CLH-35 (`dispose_notifier`, `remove_listener`):** Detect `AnimationController` (which extends `Animation<double>` rather than `ChangeNotifier`) and `mz_*`/`collection_view` controllers (`Controller`, `CollectionController`, `MzTableController`, `MzHierarchyController`, `CVController`); detect `late final`/nullable fields initialized in `initState()` or `??=` lazy getters, conditional `?:` creations, list literals of controllers, fields referenced in other field initializers, inline closure listeners, and `addListener` calls inside `build()`; prevent wrong-receiver spoofing (`other.c.dispose()`, `other.c.removeListener()`) by matching exact receivers instead of suffix segments.
- **CLH-36 (false positives):** Stop flagging static lookups (`PrimaryScrollController.of`, `DefaultTabController.of`, `ScaffoldMessenger.of`, `*.of`/`*.maybeOf`) and base-class ownership wrappers (`own(...)`) as unowned allocations; recognize `for`/`forEach` disposal loops and tear-off cleanup lists; skip `remove_listener` on owned notifiers disposed by the same `State`; unwrap `!` null-assertions in `getTargetName`; resolve local variable aliases and parameterized helper calls; read `didUpdateWidget`'s actual parameter name; isolate independent public entry-point methods on non-`State` classes in `duplicate_listener`.
- **CLH-37 (quick fixes):** Guard `AddRemoveListenerCall` against out-of-scope local/parameter targets and closures; only offer `UseAutoDisposeListener` when `addAutoDisposeListener` resolves in scope; rewrite `widget.` only inside `didUpdateWidget` using its actual parameter name in `AddRemoveBeforeAdd`; emit null-aware `?.dispose()` / `?.removeListener()` for nullable fields and loop disposal for controller lists; support arrow-body `void dispose() => super.dispose();`; removed `// coverage:ignore-file` and added automated quick-fix compilation tests.
- **API-15 / CLH-38 (`controller_listen_in_callback`):** Target current static `*.of` / `*.maybeOf` lookups declaring a `bool listen` parameter (such as `ControllerProvider.of`, `CVController.of`, `CollectionView.of`, `CVDefaultController.of`, `CVScope.of`, and `CVTheme.of`) alongside `Controller.ofType`/`maybeOfType`, and stop flagging listening lookups in `didChangeDependencies`, getters, non-`void` build helpers, static `of` helpers, and synchronous `.map(...)` calls inside `build()`.
- Hardened `duplicate_listener` to isolate nested closures, `try`/`catch` blocks, loops, and collection elements, and hardened `IgnoreInfo` directive parsing against edge-case comments and `mz_lints/`-prefixed rule names.

### Documentation

- README: updated rule descriptions and examples for `ControllerProvider.of` (replacing obsolete `Controller.ofType`), `AnimationController` / `initState` / `??=` disposal detection, owned-and-disposed listener handling, and requirements/compatibility (`analyzer >=9.0.0 <11.0.0` through `analysis_server_plugin ^0.3.4`, `analyzer_plugin >=0.13.11 <0.15.0`).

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
