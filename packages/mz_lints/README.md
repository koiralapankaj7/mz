<div align="center">

# mz_lints

**Custom Dart analyzer lint rules & quick fixes for Flutter apps — catch `ChangeNotifier` / `AnimationController` disposal leaks, forgotten listeners, and unsafe inherited controller lookups at edit time.**

[![pub package](https://img.shields.io/pub/v/mz_lints.svg)](https://pub.dev/packages/mz_lints)
[![CI](https://github.com/koiralapankaj7/mz/actions/workflows/ci.yml/badge.svg)](https://github.com/koiralapankaj7/mz/actions/workflows/ci.yml)
[![codecov](https://codecov.io/gh/koiralapankaj7/mz/branch/main/graph/badge.svg?flag=mz_lints)](https://codecov.io/gh/koiralapankaj7/mz)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](https://opensource.org/licenses/MIT)

![Dart Analyzer Plugin](https://img.shields.io/badge/Dart-Analyzer%20Plugin-0175C2?logo=dart&logoColor=white)
![Quick Fixes](https://img.shields.io/badge/IDE-Quick%20Fixes-brightgreen)

[Available Rules](#available-rules) • [Installation](#installation) • [Rule Details](#rule-details) • [Compatibility](#requirements--compatibility)

</div>

---

## Available Rules

| Rule | Description | Quick Fixes |
| ---- | ----------- | ----------- |
| `dispose_notifier` | Disposable notifiers and controllers created in `State` (inline, `initState`, or `??=`) must be disposed or closed | Add dispose method, Add dispose call |
| `remove_listener` | Listeners added to `Listenable`s must be removed in `dispose` (unless the target is created and disposed by the same `State`) | Add `removeListener` call, Use `addAutoDisposeListener` (when defined in scope) |
| `duplicate_listener` | Listeners should not be added multiple times without intervening removal, or again on every rebuild | Remove duplicate `addListener` call, Add `removeListener` before `addListener` |
| `controller_listen_in_callback` | Inherited lookups accepting `bool listen` (e.g. `ControllerProvider.of`/`maybeOf`, `CVController.of`/`maybeOf`, `CollectionView.of`/`maybeOf`) in callbacks should use `listen: false` | Add `'listen: false'` |

## Installation

Add `mz_lints` to your `pubspec.yaml`:

```yaml
dev_dependencies:
  mz_lints: ^0.1.0
```

Then enable the plugin in your `analysis_options.yaml`:

```yaml
# Requires Dart 3.10+ / Flutter 3.38+
plugins:
  mz_lints: ^0.1.0
```

## Rule Details

### dispose_notifier

Ensures disposable notifiers and controllers created and owned by `StatefulWidget` `State` classes (inline, via `late final` assigned in `initState()`, via `??=` lazy getters, in conditional `?:` expressions, or in list literals) are disposed:

- `AnimationController`, `TextEditingController`, `ScrollController`
- `TabController`, `PageController`, `FocusNode`, `ValueNotifier`, and any custom `ChangeNotifier` subclass
- `Controller` (`mz_core`), `CollectionController` (`mz_collection`), `MzTableController` (`mz_table`), `MzHierarchyController` (`mz_hierarchy`), and `CVController` (`collection_view`)

Static lookups such as `PrimaryScrollController.of(context)` and `DefaultTabController.of(context)` are not owned allocations and are never flagged.

Both `dispose()` and `close()` count, called directly, through a helper, getter or loop, or handed over as a tear-off (`disposers.add(_node.dispose)`). For a field such as `widget.controller ?? ScrollController()` only the controller created by the `State` has to be disposed. No quick fix is offered there, because a plain `dispose()` would also end the given controller.

**BAD:**

```dart
class _MyWidgetState extends State<MyWidget>
    with SingleTickerProviderStateMixin {
  final _controller = TextEditingController(); // LINT: not disposed
  late final AnimationController _anim; // LINT: not disposed

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(vsync: this);
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _anim,
      child: TextField(controller: _controller),
    );
  }
}
```

**GOOD:**

```dart
class _MyWidgetState extends State<MyWidget>
    with SingleTickerProviderStateMixin {
  final _controller = TextEditingController();
  late final AnimationController _anim;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(vsync: this);
  }

  @override
  void dispose() {
    _anim.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _anim,
      child: TextField(controller: _controller),
    );
  }
}
```

### remove_listener

Ensures listeners added in `initState`, `didChangeDependencies`, `didUpdateWidget`, or `build` (including inline closures and calls through parameterized helpers) are removed in `dispose()`. Nothing has to be removed from an object that the `State` creates and disposes itself, or from an animation derived from one:

**BAD:**

```dart
class _MyWidgetState extends State<MyWidget> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChanged); // LINT: never removed
  }

  void _onChanged() {}
}
```

**GOOD:**

```dart
class _MyWidgetState extends State<MyWidget> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {}
}
```

### duplicate_listener

Warns when the same listener callback is added to an object that still has it, under whatever name, or added on every run of `didChangeDependencies`, `didUpdateWidget` or `build`. Moving a listener from the old object to the new one is fine in either order (respecting mutually exclusive `if`/`switch` branches, custom `didUpdateWidget` parameter names, parameterized helpers, independent public methods on non-`State` classes, `addListener` vs `addStatusListener`, and `mz_core`'s distinct `key:`/`predicate:` scopes):

**BAD:**

```dart
class _MyWidgetState extends State<MyWidget> {
  @override
  void initState() {
    super.initState();
    _controller.addListener(_onChanged);
    _controller.addListener(_onChanged); // LINT: duplicate without removal
  }

  void _onChanged() {}
}
```

**GOOD:**

```dart
class _MyWidgetState extends State<MyWidget> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(MyWidget old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onChanged);
      widget.controller.addListener(_onChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {}
}
```

### controller_listen_in_callback

Warns when calling inherited-widget lookups that accept a `bool listen` parameter (such as `ControllerProvider.of` / `ControllerProvider.maybeOf`, `CVController.of` / `maybeOf`, `CollectionView.of` / `maybeOf`, `CVDefaultController.of`, `CVScope.of`, `CVTheme.of`, or custom `of` / `maybeOf` / `Controller.ofType` APIs with `{bool listen = true}`) inside event/async callbacks, `initState`, or `dispose` without `listen: false`.

Listening lookups inside `build`, `didChangeDependencies`, getters, non-`void` build helpers, widget-returning builders, and synchronous `.map(...)` transforms inside `build` are not flagged.

**BAD:**

```dart
ElevatedButton(
  onPressed: () {
    // Registers an unnecessary rebuild dependency from a callback
    final controller = ControllerProvider.of<MyController>(context);
    controller.doSomething();
  },
  child: const Text('Run'),
)
```

**GOOD:**

```dart
ElevatedButton(
  onPressed: () {
    final controller = ControllerProvider.of<MyController>(
      context,
      listen: false,
    );
    controller.doSomething();
  },
  child: const Text('Run'),
)
```

## Suppressing Rules

You can suppress rules using standard Dart ignore comments:

**Suppress for entire file:**

```dart
// ignore_for_file: dispose_notifier, remove_listener

class MyWidget extends StatefulWidget {
  // ...
}
```

**Suppress for a single line:**

```dart
class _MyWidgetState extends State<MyWidget> {
  // ignore: dispose_notifier
  final _controller = TextEditingController();
}
```

## Requirements & Compatibility

- **Dart SDK:** 3.10.0 or later
- **Flutter:** 3.38.0 or later (for Flutter projects)
- **Analyzer constraint:** `analyzer: ">=9.0.0 <11.0.0"` and `analyzer_plugin: ">=0.13.11 <0.15.0"`, required by `analysis_server_plugin ^0.3.4`.

### Compatibility Notes

- **Using `plugins:` in `analysis_options.yaml` (recommended):** The Dart Analysis Server resolves analyzer plugins in an isolated package graph, so enabling `mz_lints` under `plugins:` in `analysis_options.yaml` does **not** restrict the `analyzer` version used by your application, `build_runner`, or other `dev_dependencies`.
- **Direct `dev_dependencies` / Dart workspaces:** If you add `mz_lints` to `dev_dependencies` (or include it in a Pub workspace) alongside packages that require `analyzer >=11.0.0` or conflicting `test_api` versions, Pub version resolution may fail until `analysis_server_plugin` supports newer `analyzer` majors. In those setups, omit `mz_lints` from `pubspec.yaml` and configure it solely via `analysis_options.yaml` `plugins:`.

## Related

This package is part of the [mz](https://github.com/koiralapankaj7/mz) ecosystem alongside [mz_core](https://pub.dev/packages/mz_core).

## License

MIT License - see the [LICENSE](https://github.com/koiralapankaj7/mz/blob/main/LICENSE) file for details.
