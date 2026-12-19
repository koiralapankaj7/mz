<div align="center">

# mz_lints

**Custom Dart analyzer lint rules & quick fixes for Flutter apps — catch `ChangeNotifier` disposal leaks, forgotten listeners, and unsafe `Controller` lookups at edit time.**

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
| `dispose_notifier` | ChangeNotifier subclasses created in State must be disposed | Add dispose method, Add dispose call |
| `remove_listener` | Listeners added to Listenables must be removed in dispose | Add removeListener call, Use `addAutoDisposeListener` |
| `duplicate_listener` | Listeners should not be added multiple times without intervening removal | Remove duplicate addListener call, Add removeListener before addListener |
| `controller_listen_in_callback` | `Controller.ofType`/`maybeOfType` in callbacks should use `listen: false` | Add 'listen: false' |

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

Ensures `ChangeNotifier` subclasses created in StatefulWidget State classes are disposed:

- `TextEditingController`, `ScrollController`, `AnimationController`
- `TabController`, `PageController`, `FocusNode`
- `ValueNotifier`, and any custom `ChangeNotifier` subclass

**BAD:**

```dart
class _MyWidgetState extends State<MyWidget> {
  final _controller = TextEditingController(); // LINT: not disposed
  
  @override
  Widget build(BuildContext context) {
    return TextField(controller: _controller);
  }
}
```

**GOOD:**

```dart
class _MyWidgetState extends State<MyWidget> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
  
  @override
  Widget build(BuildContext context) {
    return TextField(controller: _controller);
  }
}
```

### remove_listener

Ensures listeners added in `initState`, `didChangeDependencies`, or `didUpdateWidget` are removed in `dispose`:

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

Warns when the same listener callback is added multiple times on the same target without an intervening removal (respecting mutually exclusive `if`/`switch` branches, `addListener` vs `addStatusListener`, and `mz_core`'s distinct `key:`/`predicate:` scopes):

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
    _controller.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(MyWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    oldWidget.controller.removeListener(_onChanged);
    widget.controller.addListener(_onChanged);
  }

  void _onChanged() {}
}
```

### controller_listen_in_callback

Warns when calling `Controller.ofType()` or `Controller.maybeOfType()` (e.g., Flutter-layer inherited-widget controller lookups) inside non-widget-returning callbacks without `listen: false`:

**BAD:**

```dart
void _onButtonPressed() {
  // Will cause unnecessary rebuilds
  final controller = Controller.ofType<MyController>(context);
  controller.doSomething();
}
```

**GOOD:**

```dart
void _onButtonPressed() {
  final controller = Controller.ofType<MyController>(context, listen: false);
  controller.doSomething();
}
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
