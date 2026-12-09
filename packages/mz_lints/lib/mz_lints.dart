/// Custom analyzer plugin lint rules and quick fixes for Flutter state
/// management.
///
/// This library registers warning-level rules that catch common Flutter
/// state-management mistakes, including Flutter-layer controller lookups and
/// `Listenable` / `ChangeNotifier` lifecycle bugs:
///
/// * [ControllerListenInCallback], which warns when `Controller.ofType` or
///   `Controller.maybeOfType` (Flutter-layer controller lookup helpers) is
///   called inside a callback without `listen: false`.
/// * [DisposeNotifier], which verifies that used `ChangeNotifier` fields
///   created in `State` classes are disposed in `dispose()`.
/// * [RemoveListener], which verifies that `addListener` and
///   `addStatusListener` calls have matching removals in `dispose()`.
/// * [DuplicateListener], which warns when the same listener is registered
///   multiple times without an intervening removal.
///
/// ## Configuration
///
/// Listing `mz_lints` under top-level `plugins` in `analysis_options.yaml`
/// enables all warning rules by default:
///
/// ```yaml
/// plugins:
///   mz_lints: ^0.1.0
/// ```
library;

import 'package:analysis_server_plugin/plugin.dart';
import 'package:analysis_server_plugin/registry.dart';
import 'package:mz_lints/src/fixes/controller_listen_fix.dart';
import 'package:mz_lints/src/fixes/dispose_notifier_fix.dart';
import 'package:mz_lints/src/fixes/duplicate_listener_fix.dart';
import 'package:mz_lints/src/fixes/remove_listener_fix.dart';
import 'package:mz_lints/src/rules/controller_listen_in_callback.dart';
import 'package:mz_lints/src/rules/dispose_notifier.dart';
import 'package:mz_lints/src/rules/duplicate_listener.dart';
import 'package:mz_lints/src/rules/remove_listener.dart';

/// The plugin singleton loaded by the Dart analysis server.
///
/// Automatically discovered and loaded when `mz_lints` is listed under
/// top-level `plugins` in `analysis_options.yaml`.
final plugin = MzLintsPlugin();

/// An analysis server [Plugin] providing custom lint rules and quick fixes for
/// Flutter state management and listener lifecycles.
///
/// Registers warning-level rules enabled by default:
///
/// * [ControllerListenInCallback] with [AddListenFalse].
/// * [DisposeNotifier] with [AddDisposeMethod] and [AddDisposeCall].
/// * [DuplicateListener] with [RemoveDuplicateListener] and
///   [AddRemoveBeforeAdd].
/// * [RemoveListener] with [AddRemoveListenerCall] and
///   [UseAutoDisposeListener].
///
/// See also:
///
/// * [plugin], which is the top-level instance loaded by the analysis server.
class MzLintsPlugin extends Plugin {
  @override
  String get name => 'mz_lints';

  @override
  void register(PluginRegistry registry) {
    // Register as warning rules (enabled by default, no need to list in linter)
    registry.registerWarningRule(ControllerListenInCallback());
    registry.registerWarningRule(DisposeNotifier());
    registry.registerWarningRule(DuplicateListener());
    registry.registerWarningRule(RemoveListener());

    // Register quick fixes for controller_listen_in_callback
    registry.registerFixForRule(
      ControllerListenInCallback.code,
      AddListenFalse.new,
    );

    // Register quick fixes for dispose_notifier
    registry.registerFixForRule(DisposeNotifier.code, AddDisposeMethod.new);
    registry.registerFixForRule(DisposeNotifier.code, AddDisposeCall.new);

    // Register quick fixes for duplicate_listener
    registry.registerFixForRule(
      DuplicateListener.code,
      RemoveDuplicateListener.new,
    );
    registry.registerFixForRule(DuplicateListener.code, AddRemoveBeforeAdd.new);

    // Register quick fixes for remove_listener
    registry.registerFixForRule(RemoveListener.code, AddRemoveListenerCall.new);
    registry.registerFixForRule(
      RemoveListener.code,
      UseAutoDisposeListener.new,
    );

    // To register as lint (must be explicitly enabled), use:
    // registry.registerLintRule(MyRule());

    // To register an assist (not tied to a diagnostic), use:
    // registry.registerAssist(MyAssist.new);
  }
}
