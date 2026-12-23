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

import 'package:mz_lints/src/utils/disposable_utils.dart';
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
/// * [PostfixExpression] (`!`) and [ParenthesizedExpression] wrappers are
///   unwrapped (e.g. `_s!` -> `'_s'`).
///
/// Returns `null` if [target] is `null` or is not one of the supported
/// expression types above. Used by [RemoveListener] and [DuplicateListener]
/// to match `addListener` calls with corresponding `removeListener` calls.
String? getTargetName(Expression? target) {
  var expr = target;
  while (true) {
    if (expr is ParenthesizedExpression) {
      expr = expr.expression;
    } else if (expr is PostfixExpression && expr.operator.lexeme == '!') {
      expr = expr.operand;
    } else {
      break;
    }
  }
  if (expr == null) return null;
  if (expr is SimpleIdentifier) return expr.name;
  if (expr is PrefixedIdentifier) {
    return '${expr.prefix.name}.${expr.identifier.name}';
  }
  if (expr is PropertyAccess) {
    final targetStr = getTargetName(expr.target);
    if (targetStr != null) {
      return '$targetStr.${expr.propertyName.name}';
    }
    return expr.propertyName.name;
  }
  return null;
}

/// Resolves the logical target name for a listener [MethodInvocation],
/// handling cascades on inline field creations such as
/// `_a = AnimationController(vsync: this)..addListener(_on)`.
String? resolveInvocationTargetName(MethodInvocation node) {
  final direct = getTargetName(node.realTarget);
  if (direct != null) return direct;

  if (node.isCascaded && node.parent is CascadeExpression) {
    final cascadeParent = node.parent!.parent;
    if (cascadeParent is AssignmentExpression &&
        identical(cascadeParent.rightHandSide, node.parent)) {
      return getTargetName(cascadeParent.leftHandSide);
    }
    if (cascadeParent is VariableDeclaration &&
        identical(cascadeParent.initializer, node.parent)) {
      return cascadeParent.name.lexeme;
    }
  }
  return null;
}

/// Substitutes parameter names using [bindings] in a dotted [targetName].
String? substituteTargetBindings(
  String? targetName,
  Map<String, String> bindings,
) {
  if (targetName == null || bindings.isEmpty) return targetName;
  final direct = bindings[targetName];
  if (direct != null) return direct;
  final dotIdx = targetName.indexOf('.');
  if (dotIdx > 0) {
    final prefix = targetName.substring(0, dotIdx);
    final bound = bindings[prefix];
    if (bound != null) {
      return '$bound${targetName.substring(dotIdx)}';
    }
  }
  return targetName;
}

/// A lint rule that verifies listeners added to `Listenable` objects in
/// `State` classes are removed in `dispose()`.
///
/// Detects `addListener` and `addStatusListener` calls made during
/// `initState`, `didChangeDependencies`, `didUpdateWidget`, or `build`
/// (including transitively through helper methods) and verifies a matching
/// `removeListener` or `removeStatusListener` call exists in `dispose()`,
/// unless the target notifier is owned and `.dispose()`d by the same `State`.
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
///   `addAutoDisposeListener` when defined in scope.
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
    if (!isStateClass(node)) return;
    final classBody = node.body;
    if (classBody is! BlockClassBody) return;
    _analyzeStateDeclaration(
      node,
      classBody,
      node.declaredFragment?.element,
    );
  }

  @override
  void visitMixinDeclaration(MixinDeclaration node) {
    if (!isStateMixin(node)) return;
    _analyzeStateDeclaration(
      node,
      node.body,
      node.declaredFragment?.element,
    );
  }

  void _analyzeStateDeclaration(
    AstNode node,
    BlockClassBody classBody,
    InterfaceElement? enclosingElement,
  ) {
    final addListenersByMethod = <String, List<_ListenerInfo>>{};
    final removeListenersByMethod = <String, List<_ListenerInfo>>{};
    final methodCallsByMethod = <String, List<_HelperCall>>{};
    final methodParamsByMethod = <String, List<String>>{};
    final disposedScopesByMethod = <String, List<String>>{};
    final scopeRemovalsByScope = <String, List<_ListenerInfo>>{};
    final lifecycleMethodNames = <String>[];
    String? disposeMethodName;

    final collector = _CombinedListenerCollector(
      addListenersByMethod: addListenersByMethod,
      removeListenersByMethod: removeListenersByMethod,
      methodCallsByMethod: methodCallsByMethod,
      disposedScopesByMethod: disposedScopesByMethod,
      scopeRemovalsByScope: scopeRemovalsByScope,
      enclosingElement: enclosingElement,
    );

    for (final member in classBody.members) {
      if (member is MethodDeclaration) {
        final methodName = member.name.lexeme;
        final params = <String>[];
        final formalParams = member.parameters?.parameters;
        if (formalParams != null) {
          for (final p in formalParams) {
            final name = p.name?.lexeme;
            if (name != null) params.add(name);
          }
        }
        methodParamsByMethod[methodName] = params;

        collector.startMethod(methodName);
        member.accept(collector);

        if (methodName == 'initState' ||
            methodName == 'didChangeDependencies' ||
            methodName == 'didUpdateWidget' ||
            methodName == 'build') {
          lifecycleMethodNames.add(methodName);
        } else if (methodName == 'dispose') {
          disposeMethodName = methodName;
        }
      }
    }

    if (lifecycleMethodNames.isEmpty) return;

    // Collect addListener calls from lifecycle methods (including through
    // helpers with parameter substitution).
    final addedListeners = <_ListenerInfo>[];
    final visitedAdd = <String>{};
    for (final lifecycle in lifecycleMethodNames) {
      _collectListenersTransitively(
        lifecycle,
        const <String, String>{},
        addListenersByMethod,
        methodCallsByMethod,
        methodParamsByMethod,
        addedListeners,
        visitedAdd,
        0,
      );
    }

    if (addedListeners.isEmpty) return;

    // Determine fields owned and disposed by this State; disposing an owned
    // notifier clears all listeners attached to it.
    final ownedFields = findOwnedDisposableFields(classBody, enclosingElement);
    final disposedFields = collectDisposedFieldNames(
      classBody,
      enclosingElement,
    );
    final ownedAndDisposed = ownedFields.keys.toSet().intersection(
      disposedFields,
    );

    // Collect removeListener calls from dispose (including through helpers
    // and any DisposalScope disposed in dispose()).
    final removedListeners = <_ListenerInfo>[];
    if (disposeMethodName != null) {
      _collectListenersTransitively(
        disposeMethodName,
        const <String, String>{},
        removeListenersByMethod,
        methodCallsByMethod,
        methodParamsByMethod,
        removedListeners,
        <String>{},
        0,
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

    // Find unremoved listeners (must match callback, exact target, and kind).
    final unremovedListeners = <_ListenerInfo>[];
    for (final added in addedListeners) {
      // Listeners on an owned notifier that is disposed in dispose() do not
      // leak and do not require explicit removeListener calls.
      if (added.targetName != null &&
          ownedAndDisposed.contains(added.targetName)) {
        continue;
      }

      if (added.isClosure) {
        // Inline closure listeners can never be removed by removeListener().
        unremovedListeners.add(added);
        continue;
      }

      final isRemoved = removedListeners.any(
        (removed) =>
            !removed.isClosure &&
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

  void _collectListenersTransitively(
    String methodName,
    Map<String, String> paramBindings,
    Map<String, List<_ListenerInfo>> listenersByMethod,
    Map<String, List<_HelperCall>> methodCallsByMethod,
    Map<String, List<String>> methodParamsByMethod,
    List<_ListenerInfo> result,
    Set<String> visited,
    int depth,
  ) {
    if (depth > 16) return;
    final visitKey = paramBindings.isEmpty
        ? methodName
        : '$methodName(${paramBindings.entries.map((e) => '${e.key}=${e.value}').join(',')})';
    if (!visited.add(visitKey)) return;

    final listeners = listenersByMethod[methodName];
    if (listeners != null) {
      if (paramBindings.isEmpty) {
        result.addAll(listeners);
      } else {
        for (final info in listeners) {
          result.add(
            info.withTargetName(
              substituteTargetBindings(info.targetName, paramBindings),
            ),
          );
        }
      }
    }

    final calls = methodCallsByMethod[methodName];
    if (calls != null) {
      for (final call in calls) {
        final calleeParams = methodParamsByMethod[call.callee];
        final calleeBindings = <String, String>{};
        if (calleeParams != null && call.argTargets.isNotEmpty) {
          final count = calleeParams.length < call.argTargets.length
              ? calleeParams.length
              : call.argTargets.length;
          for (var i = 0; i < count; i++) {
            final boundArg = substituteTargetBindings(
              call.argTargets[i],
              paramBindings,
            );
            if (boundArg != null) {
              calleeBindings[calleeParams[i]] = boundArg;
            }
          }
        }
        _collectListenersTransitively(
          call.callee,
          calleeBindings,
          listenersByMethod,
          methodCallsByMethod,
          methodParamsByMethod,
          result,
          visited,
          depth + 1,
        );
      }
    }
  }

  void _collectStringsTransitively(
    String methodName,
    Map<String, List<String>> valuesByMethod,
    Map<String, List<_HelperCall>> methodCallsByMethod,
    Set<String> result,
    Set<String> visited,
  ) {
    if (!visited.add(methodName)) return;
    final values = valuesByMethod[methodName];
    if (values != null) result.addAll(values);
    final calls = methodCallsByMethod[methodName];
    if (calls != null) {
      for (final call in calls) {
        _collectStringsTransitively(
          call.callee,
          valuesByMethod,
          methodCallsByMethod,
          result,
          visited,
        );
      }
    }
  }

  // Exact target matching (never `.split('.').last` which allows spoofing).
  bool _targetMatches(String? added, String? removed) => added == removed;
}

class _HelperCall {
  final String callee;
  final List<String?> argTargets;

  _HelperCall(this.callee, this.argTargets);
}

class _ListenerInfo {
  final String? targetName;
  final String callbackName;
  final bool isStatusListener;
  final bool isClosure;
  final AstNode node;

  _ListenerInfo({
    required this.targetName,
    required this.callbackName,
    required this.isStatusListener,
    required this.node,
    this.isClosure = false,
  });

  _ListenerInfo withTargetName(String? newTarget) => _ListenerInfo(
    targetName: newTarget,
    callbackName: callbackName,
    isStatusListener: isStatusListener,
    isClosure: isClosure,
    node: node,
  );
}

String? _extractCallbackName(Expression callback) {
  if (callback is SimpleIdentifier) return callback.name;
  if (callback is PrefixedIdentifier) return callback.identifier.name;
  if (callback is PropertyAccess) return callback.propertyName.name;
  return null;
}

class _CombinedListenerCollector extends RecursiveAstVisitor<void> {
  final Map<String, List<_ListenerInfo>> addListenersByMethod;
  final Map<String, List<_ListenerInfo>> removeListenersByMethod;
  final Map<String, List<_HelperCall>> methodCallsByMethod;
  final Map<String, List<String>> disposedScopesByMethod;
  final Map<String, List<_ListenerInfo>> scopeRemovalsByScope;
  final InterfaceElement? enclosingElement;

  String currentMethod = '';
  final Map<String, String> _localAliases = <String, String>{};

  _CombinedListenerCollector({
    required this.addListenersByMethod,
    required this.removeListenersByMethod,
    required this.methodCallsByMethod,
    required this.disposedScopesByMethod,
    required this.scopeRemovalsByScope,
    required this.enclosingElement,
  });

  void startMethod(String name) {
    currentMethod = name;
    _localAliases.clear();
  }

  String? _resolveTarget(String? rawTarget) {
    if (rawTarget == null) return null;
    return substituteTargetBindings(rawTarget, _localAliases);
  }

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    final init = node.initializer;
    if (init != null) {
      final rhsTarget = _resolveTarget(getTargetName(init));
      if (rhsTarget != null) {
        _localAliases[node.name.lexeme] = rhsTarget;
      }
    }
    super.visitVariableDeclaration(node);
  }

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    if (node.operator.lexeme == '=') {
      final lhsField = extractOwnFieldName(node.leftHandSide, enclosingElement);
      final rhs = node.rightHandSide;
      if (lhsField != null &&
          rhs is SimpleIdentifier &&
          rhs.element is LocalVariableElement) {
        // Track `_dep = next;` so subsequent `next.addListener(...)` matches
        // `_dep?.removeListener(...)` in `dispose()`.
        _localAliases[rhs.name] = lhsField;
      } else if (node.leftHandSide is SimpleIdentifier &&
          (node.leftHandSide as SimpleIdentifier).element
              is LocalVariableElement) {
        final rhsTarget = _resolveTarget(getTargetName(rhs));
        if (rhsTarget != null) {
          _localAliases[(node.leftHandSide as SimpleIdentifier).name] =
              rhsTarget;
        }
      }
    }
    super.visitAssignmentExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final methodName = node.methodName.name;
    final realTarget = node.realTarget;

    if (methodName == 'dispose' || methodName == 'disposeSync') {
      final scopeName = extractOwnFieldName(realTarget, enclosingElement);
      if (scopeName != null) {
        disposedScopesByMethod
            .putIfAbsent(currentMethod, () => <String>[])
            .add(scopeName);
      }
    }

    // Track DisposalScope.add(() => controller.removeListener(_fn)).
    if (methodName == 'add' && node.argumentList.arguments.isNotEmpty) {
      final scopeName = extractOwnFieldName(realTarget, enclosingElement);
      if (scopeName != null) {
        final cleanup = node.argumentList.arguments.first;
        final removals = <_ListenerInfo>[];
        cleanup.accept(_ScopedRemovalCollector(removals, _localAliases));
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
        final firstArg = args.first;
        final targetName = _resolveTarget(resolveInvocationTargetName(node));
        final isStatus =
            methodName == 'addStatusListener' ||
            methodName == 'removeStatusListener';

        if (firstArg is FunctionExpression && isAdd) {
          addListenersByMethod
              .putIfAbsent(currentMethod, () => <_ListenerInfo>[])
              .add(
                _ListenerInfo(
                  targetName: targetName,
                  callbackName: '<closure>',
                  isStatusListener: isStatus,
                  isClosure: true,
                  node: node,
                ),
              );
        } else {
          final callbackName = _extractCallbackName(firstArg);
          if (callbackName != null) {
            final info = _ListenerInfo(
              targetName: targetName,
              callbackName: callbackName,
              isStatusListener: isStatus,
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
    }

    // Check for local method calls (unqualified, `this.m()`, or `this..m()`).
    if (realTarget == null || realTarget is ThisExpression) {
      final argTargets = <String?>[
        for (final arg in node.argumentList.arguments)
          if (arg is NamedExpression)
            null
          else
            _resolveTarget(getTargetName(arg)),
      ];
      methodCallsByMethod
          .putIfAbsent(currentMethod, () => <_HelperCall>[])
          .add(_HelperCall(methodName, argTargets));
    }

    super.visitMethodInvocation(node);
  }
}

class _ScopedRemovalCollector extends RecursiveAstVisitor<void> {
  final List<_ListenerInfo> removals;
  final Map<String, String> localAliases;

  _ScopedRemovalCollector(this.removals, this.localAliases);

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final methodName = node.methodName.name;
    if (methodName == 'removeListener' ||
        methodName == 'removeStatusListener') {
      final args = node.argumentList.arguments;
      if (args.isNotEmpty) {
        final callbackName = _extractCallbackName(args.first);
        if (callbackName != null) {
          final target = substituteTargetBindings(
            resolveInvocationTargetName(node),
            localAliases,
          );
          removals.add(
            _ListenerInfo(
              targetName: target,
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
