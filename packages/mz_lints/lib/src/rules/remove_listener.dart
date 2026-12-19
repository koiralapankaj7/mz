/// @docImport 'package:mz_lints/src/fixes/remove_listener_fix.dart';
/// @docImport 'package:mz_lints/src/rules/duplicate_listener.dart';
library;

import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/error/error.dart';

import 'package:mz_lints/src/utils/ignore_info.dart';

/// Extracts a normalized dotted target name from [target] for listener
/// matching.
///
/// Converts supported receiver expressions to strings:
///
/// * [SimpleIdentifier]: `_controller` -> `'_controller'`.
/// * [PrefixedIdentifier]: `widget.controller` -> `'widget.controller'`.
/// * [PropertyAccess]: `a.b.c` -> `'a.b.c'`, or `target.propertyName.name`
///   when the receiver expression cannot be represented as a dotted path.
///
/// Returns `null` if [target] is `null` or is not one of the supported
/// expression types above. Used by [RemoveListener] and [DuplicateListener]
/// to match `addListener` calls with corresponding `removeListener` calls.
String? getTargetName(Expression? target) {
  if (target == null) return null;
  if (target is SimpleIdentifier) return target.name;
  if (target is PrefixedIdentifier) {
    return '${target.prefix.name}.${target.identifier.name}';
  }
  if (target is PropertyAccess) {
    final targetStr = getTargetName(target.target);
    if (targetStr != null) {
      return '$targetStr.${target.propertyName.name}';
    }
    return target.propertyName.name;
  }
  return null;
}

/// A lint rule that verifies listeners added to `Listenable` objects in
/// `State` classes are removed in `dispose()`.
///
/// Detects `addListener` and `addStatusListener` calls made during
/// `initState`, `didChangeDependencies`, or `didUpdateWidget` (including
/// transitively through helper methods) and verifies a matching
/// `removeListener` or `removeStatusListener` call exists in `dispose()`.
///
/// **BAD:**
/// ```dart
/// class _MyWidgetState extends State<MyWidget> {
///   @override
///   void initState() {
///     super.initState();
///     widget.controller.addListener(_onChanged); // LINT: never removed
///   }
///
///   void _onChanged() {}
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// class _MyWidgetState extends State<MyWidget> {
///   @override
///   void initState() {
///     super.initState();
///     widget.controller.addListener(_onChanged);
///   }
///
///   @override
///   void dispose() {
///     widget.controller.removeListener(_onChanged);
///     super.dispose();
///   }
///
///   void _onChanged() {}
/// }
/// ```
///
/// See also:
///
/// * [AddRemoveListenerCall], which adds a matching removal in `dispose()`.
/// * [UseAutoDisposeListener], which replaces manual registration with
///   `addAutoDisposeListener`.
class RemoveListener extends AnalysisRule {
  /// The diagnostic code reported by this rule.
  static const LintCode code = LintCode(
    'remove_listener',
    "Listener '{0}' is added but never removed.",
    correctionMessage:
        "Call 'removeListener({0})' in the dispose() method to prevent memory "
        'leaks.',
    severity: DiagnosticSeverity.WARNING,
  );

  /// Creates a [RemoveListener] analysis rule.
  RemoveListener()
    : super(
        name: 'remove_listener',
        description:
            'Listeners added to Listenables must be removed to prevent '
            'memory leaks.',
      );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    final visitor = _Visitor(this);
    registry
      ..addClassDeclaration(this, visitor)
      ..addMixinDeclaration(this, visitor);
  }
}

class _Visitor extends SimpleAstVisitor<void> {
  final AnalysisRule rule;

  _Visitor(this.rule);

  @override
  void visitClassDeclaration(ClassDeclaration node) {
    if (!_isStateClass(node)) return;
    final classBody = node.body;
    if (classBody is! BlockClassBody) return;
    _analyzeStateDeclaration(node, classBody);
  }

  @override
  void visitMixinDeclaration(MixinDeclaration node) {
    if (!_isStateMixin(node)) return;
    _analyzeStateDeclaration(node, node.body);
  }

  void _analyzeStateDeclaration(AstNode node, BlockClassBody classBody) {
    // Single pass: collect all method info, listener operations, disposed
    // scopes, scope-registered removals, and method calls.
    final addListenersByMethod = <String, List<_ListenerInfo>>{};
    final removeListenersByMethod = <String, List<_ListenerInfo>>{};
    final methodCallsByMethod = <String, List<String>>{};
    final disposedScopesByMethod = <String, List<String>>{};
    final scopeRemovalsByScope = <String, List<_ListenerInfo>>{};
    final lifecycleMethodNames = <String>[];
    String? disposeMethodName;

    final collector = _CombinedListenerCollector(
      addListenersByMethod,
      removeListenersByMethod,
      methodCallsByMethod,
      disposedScopesByMethod,
      scopeRemovalsByScope,
    );

    for (final member in classBody.members) {
      if (member is MethodDeclaration) {
        final methodName = member.name.lexeme;
        collector.currentMethod = methodName;
        member.accept(collector);

        if (methodName == 'initState' ||
            methodName == 'didChangeDependencies' ||
            methodName == 'didUpdateWidget') {
          lifecycleMethodNames.add(methodName);
        } else if (methodName == 'dispose') {
          disposeMethodName = methodName;
        }
      }
    }

    if (lifecycleMethodNames.isEmpty) return;

    // Collect addListener calls from lifecycle methods (including through helpers)
    final addedListeners = <_ListenerInfo>[];
    final visitedAdd = <String>{};
    for (final lifecycle in lifecycleMethodNames) {
      _collectListenersTransitively(
        lifecycle,
        addListenersByMethod,
        methodCallsByMethod,
        addedListeners,
        visitedAdd,
      );
    }

    if (addedListeners.isEmpty) return;

    // Collect removeListener calls from dispose (including through helpers
    // and any DisposalScope disposed in dispose()).
    final removedListeners = <_ListenerInfo>[];
    if (disposeMethodName != null) {
      _collectListenersTransitively(
        disposeMethodName,
        removeListenersByMethod,
        methodCallsByMethod,
        removedListeners,
        <String>{},
      );
      if (scopeRemovalsByScope.isNotEmpty) {
        final disposedScopes = <String>{};
        _collectStringsTransitively(
          disposeMethodName,
          disposedScopesByMethod,
          methodCallsByMethod,
          disposedScopes,
          <String>{},
        );
        for (final scopeName in disposedScopes) {
          final scoped = scopeRemovalsByScope[scopeName];
          if (scoped != null) removedListeners.addAll(scoped);
        }
      }
    }

    // Find unremoved listeners (must match callback, target, and listener kind)
    final unremovedListeners = <_ListenerInfo>[];
    for (final added in addedListeners) {
      final isRemoved = removedListeners.any(
        (removed) =>
            removed.isStatusListener == added.isStatusListener &&
            removed.callbackName == added.callbackName &&
            _targetMatches(added.targetName, removed.targetName),
      );
      if (!isRemoved) {
        unremovedListeners.add(added);
      }
    }

    if (unremovedListeners.isEmpty) return;

    final unit = node.root as CompilationUnit;
    final ignoreInfo = IgnoreInfo.fromUnit(unit);
    final ruleName = RemoveListener.code.lowerCaseName;

    if (ignoreInfo.isIgnoredForFile(ruleName)) return;

    for (final added in unremovedListeners) {
      if (!ignoreInfo.isIgnoredAtNode(ruleName, added.node, unit)) {
        rule.reportAtNode(added.node, arguments: [added.callbackName]);
      }
    }
  }

  // Collects listeners from a method transitively through method calls.
  void _collectListenersTransitively(
    String methodName,
    Map<String, List<_ListenerInfo>> listenersByMethod,
    Map<String, List<String>> methodCallsByMethod,
    List<_ListenerInfo> result,
    Set<String> visited,
  ) {
    if (!visited.add(methodName)) return;

    final listeners = listenersByMethod[methodName];
    if (listeners != null) {
      result.addAll(listeners);
    }

    final calls = methodCallsByMethod[methodName];
    if (calls != null) {
      for (final calledMethod in calls) {
        _collectListenersTransitively(
          calledMethod,
          listenersByMethod,
          methodCallsByMethod,
          result,
          visited,
        );
      }
    }
  }

  void _collectStringsTransitively(
    String methodName,
    Map<String, List<String>> valuesByMethod,
    Map<String, List<String>> methodCallsByMethod,
    Set<String> result,
    Set<String> visited,
  ) {
    if (!visited.add(methodName)) return;
    final values = valuesByMethod[methodName];
    if (values != null) result.addAll(values);
    final calls = methodCallsByMethod[methodName];
    if (calls != null) {
      for (final calledMethod in calls) {
        _collectStringsTransitively(
          calledMethod,
          valuesByMethod,
          methodCallsByMethod,
          result,
          visited,
        );
      }
    }
  }

  // Checks if two target names match (accounting for widget.x vs x patterns).
  bool _targetMatches(String? added, String? removed) {
    if (added == null && removed == null) return true;
    if (added == null || removed == null) return false;
    if (added == removed) return true;
    final addedParts = added.split('.');
    final removedParts = removed.split('.');
    return addedParts.last == removedParts.last;
  }

  bool _isStateClass(ClassDeclaration node) {
    final extendsClause = node.extendsClause;
    if (extendsClause == null) return false;
    final element = extendsClause.superclass.element;
    return element != null && _extendsState(element);
  }

  bool _isStateMixin(MixinDeclaration node) {
    final constraints = node.onClause?.superclassConstraints;
    if (constraints == null) return false;
    for (final constraint in constraints) {
      final element = constraint.element;
      if (element != null && _extendsState(element)) return true;
    }
    return false;
  }

  bool _extendsState(Element element) {
    if (element is! InterfaceElement) return false;

    if (element.name == 'State') {
      final library = element.library;
      final libraryName = library.name;
      if (libraryName != null && libraryName.startsWith('flutter.')) {
        return true;
      }
      final libraryId = library.identifier;
      if (libraryId.contains('flutter')) {
        return true;
      }
    }

    final supertype = element.supertype;
    if (supertype != null) {
      if (_extendsState(supertype.element)) return true;
    }

    return false;
  }
}

// Information about a listener call.
class _ListenerInfo {
  final String? targetName;
  final String callbackName;
  final bool isStatusListener;
  final AstNode node;

  _ListenerInfo({
    required this.targetName,
    required this.callbackName,
    required this.isStatusListener,
    required this.node,
  });
}

String? _extractCallbackName(Expression callback) {
  if (callback is SimpleIdentifier) return callback.name;
  if (callback is PrefixedIdentifier) return callback.identifier.name;
  if (callback is PropertyAccess) return callback.propertyName.name;
  return null;
}

String? _extractScopeName(Expression? target) {
  if (target is SimpleIdentifier) return target.name;
  if (target is PrefixedIdentifier) return target.identifier.name;
  if (target is PropertyAccess) return target.propertyName.name;
  return null;
}

// Combined visitor to collect add/remove listeners, disposed scopes,
// scope-registered removals, and method calls in one pass.
class _CombinedListenerCollector extends RecursiveAstVisitor<void> {
  final Map<String, List<_ListenerInfo>> addListenersByMethod;
  final Map<String, List<_ListenerInfo>> removeListenersByMethod;
  final Map<String, List<String>> methodCallsByMethod;
  final Map<String, List<String>> disposedScopesByMethod;
  final Map<String, List<_ListenerInfo>> scopeRemovalsByScope;
  String currentMethod = '';

  _CombinedListenerCollector(
    this.addListenersByMethod,
    this.removeListenersByMethod,
    this.methodCallsByMethod,
    this.disposedScopesByMethod,
    this.scopeRemovalsByScope,
  );

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final methodName = node.methodName.name;
    final realTarget = node.realTarget;

    if (methodName == 'dispose' || methodName == 'disposeSync') {
      final scopeName = _extractScopeName(realTarget);
      if (scopeName != null) {
        disposedScopesByMethod
            .putIfAbsent(currentMethod, () => <String>[])
            .add(scopeName);
      }
    }

    // Track DisposalScope.add(() => controller.removeListener(_fn)).
    if (methodName == 'add' && node.argumentList.arguments.isNotEmpty) {
      final scopeName = _extractScopeName(realTarget);
      if (scopeName != null) {
        final cleanup = node.argumentList.arguments.first;
        final removals = <_ListenerInfo>[];
        cleanup.accept(_ScopedRemovalCollector(removals));
        if (removals.isNotEmpty) {
          scopeRemovalsByScope
              .putIfAbsent(scopeName, () => <_ListenerInfo>[])
              .addAll(removals);
        }
      }
    }

    final isAdd =
        methodName == 'addListener' || methodName == 'addStatusListener';
    final isRemove =
        methodName == 'removeListener' || methodName == 'removeStatusListener';

    if (isAdd || isRemove) {
      final args = node.argumentList.arguments;
      if (args.isNotEmpty) {
        final callbackName = _extractCallbackName(args.first);
        if (callbackName != null) {
          final info = _ListenerInfo(
            targetName: getTargetName(realTarget),
            callbackName: callbackName,
            isStatusListener:
                methodName == 'addStatusListener' ||
                methodName == 'removeStatusListener',
            node: node,
          );
          if (isAdd) {
            addListenersByMethod
                .putIfAbsent(currentMethod, () => <_ListenerInfo>[])
                .add(info);
          } else {
            removeListenersByMethod
                .putIfAbsent(currentMethod, () => <_ListenerInfo>[])
                .add(info);
          }
        }
      }
    }

    // Check for local method calls (no target and not cascaded, or `this`).
    if ((!node.isCascaded && node.target == null) ||
        node.target is ThisExpression) {
      methodCallsByMethod
          .putIfAbsent(currentMethod, () => <String>[])
          .add(methodName);
    }

    super.visitMethodInvocation(node);
  }
}

class _ScopedRemovalCollector extends RecursiveAstVisitor<void> {
  final List<_ListenerInfo> removals;

  _ScopedRemovalCollector(this.removals);

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final methodName = node.methodName.name;
    if (methodName == 'removeListener' ||
        methodName == 'removeStatusListener') {
      final args = node.argumentList.arguments;
      if (args.isNotEmpty) {
        final callbackName = _extractCallbackName(args.first);
        if (callbackName != null) {
          removals.add(
            _ListenerInfo(
              targetName: getTargetName(node.realTarget),
              callbackName: callbackName,
              isStatusListener: methodName == 'removeStatusListener',
              node: node,
            ),
          );
        }
      }
    }
    super.visitMethodInvocation(node);
  }
}
